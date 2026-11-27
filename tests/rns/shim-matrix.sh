#!/usr/bin/env bash
# Unit matrix for the ssh shim (modules/system/rnsh-ssh.nix).
#
# The shim hardcodes the production binary and runtime paths, so this test
# copies the built script and rewrites only those four assignments. Everything
# under test (argument scanning, ledger lookup, marker, -O, identity gate) is
# the shipped text. The real binary/runtime paths are covered by the VM gate.
set -euo pipefail

: "${RNS_SHIM:?RNS_SHIM must point at the built shim}"
: "${RNS_FIXTURE:?RNS_FIXTURE must point at the synthetic fixture}"

fact() {
  sed -n "s/.*\"$1\": \"\\([0-9a-f]*\\)\".*/\\1/p" "$RNS_FIXTURE/facts.json"
}

server_dest=$(fact serverDestination)
borg_dest=$(fact borgDestination)
[ -n "$server_dest" ] && [ -n "$borg_dest" ] || {
  echo "shim-matrix: cannot read destinations from $RNS_FIXTURE/facts.json" >&2
  exit 1
}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/rns-shim.XXXXXX")
cleanup() { rm -rf "$tmp"; }
trap cleanup EXIT

cp "$RNS_SHIM" "$tmp/ssh"
chmod +x "$tmp/ssh"

cat > "$tmp/fake-ssh" <<'EOF'
#!/usr/bin/env bash
: > "$FAKE_SSH_LOG"
printf '%s\n' "$@" > "$FAKE_SSH_LOG"
exit "${FAKE_SSH_RC:-0}"
EOF
cat > "$tmp/fake-rnsh" <<'EOF'
#!/usr/bin/env bash
: > "$FAKE_RNSH_LOG"
printf '%s\n' "$@" > "$FAKE_RNSH_LOG"
exit "${FAKE_RNSH_RC:-0}"
EOF
chmod +x "$tmp/fake-ssh" "$tmp/fake-rnsh"

cp "$RNS_FIXTURE/client.id" "$tmp/identity"
cat > "$tmp/ssh-hosts" <<EOF
testserver-rns $server_dest
testserver-borg-rns $borg_dest
EOF

# Only these four assignments are rewritten; the rest of the shipped script
# is byte-identical to what production runs.
sed -i \
  -e "s|^real_ssh=.*|real_ssh=$tmp/fake-ssh|" \
  -e "s|^rnsh=.*|rnsh=$tmp/fake-rnsh|" \
  -e "s|^identity=.*|identity=$tmp/identity|" \
  -e "s|^hosts_file=.*|hosts_file=$tmp/ssh-hosts|" \
  "$tmp/ssh"

export FAKE_SSH_LOG="$tmp/fake-ssh.log"
export FAKE_RNSH_LOG="$tmp/fake-rnsh.log"
: > "$FAKE_SSH_LOG"
: > "$FAKE_RNSH_LOG"

fail() {
  echo "shim-matrix: FAIL: $*" >&2
  echo "--- shim stdout ---" >&2
  printf '%s\n' "${out:-}" >&2
  echo "--- shim stderr ---" >&2
  cat "$tmp/err" >&2 || true
  echo "--- fake ssh args ---" >&2
  cat "$FAKE_SSH_LOG" >&2 || true
  echo "--- fake rnsh args ---" >&2
  cat "$FAKE_RNSH_LOG" >&2 || true
  exit 1
}

run() {
  : > "$FAKE_SSH_LOG"
  : > "$FAKE_RNSH_LOG"
  set +e
  out=$("$tmp/ssh" "$@" 2>"$tmp/err")
  rc=$?
  set -e
}

expect_rc() {
  [ "$rc" -eq "$1" ] || fail "expected rc $1, got $rc for: $*"
}
expect_stdout() {
  grep -Fxq -- "$1" <<<"$out" || fail "expected stdout line '$1' for: $*"
}
expect_no_stdout() {
  ! grep -Fxq -- "$1" <<<"$out" || fail "unexpected stdout line '$1' for: $*"
}
expect_ssh_arg() {
  grep -Fxq -- "$1" "$FAKE_SSH_LOG" || fail "real ssh missing arg '$1' for: $*"
}
expect_rnsh_arg() {
  grep -Fxq -- "$1" "$FAKE_RNSH_LOG" || fail "rnsh missing arg '$1' for: $*"
}
expect_no_rnsh_arg() {
  ! grep -Fxq -- "$1" "$FAKE_RNSH_LOG" || fail "rnsh unexpectedly got arg '$1' for: $*"
}
expect_ssh_used() {
  [ -s "$FAKE_SSH_LOG" ] || fail "real ssh was not used for: $*"
}
expect_rnsh_used() {
  [ -s "$FAKE_RNSH_LOG" ] || fail "rnsh was not used for: $*"
}
expect_rnsh_unused() {
  [ ! -s "$FAKE_RNSH_LOG" ] || fail "rnsh was unexpectedly used for: $*"
}

# 1. Ordinary host: untouched fall-through to real ssh.
run plain.example
expect_rc 0
expect_ssh_used "plain.example"
expect_ssh_arg "plain.example"
expect_rnsh_unused "plain.example"
expect_no_stdout started

# 2. borg repo string: mapped to the ledger destination, no nix marker.
run borg@testserver-borg-rns:.
expect_rc 0
expect_rnsh_used "borg repo"
expect_rnsh_arg "--rnsconfig"
expect_rnsh_arg "/var/lib/reticulum"
expect_rnsh_arg "-i"
expect_rnsh_arg "$tmp/identity"
expect_rnsh_arg "$borg_dest"
expect_no_rnsh_arg "borg@testserver-borg-rns:."

# 3. Nix-style remote command after `--`: marker is required.
run -o LocalCommand="echo started" testserver-rns -- nix-daemon --stdio
expect_rc 0
expect_rnsh_used "nix --"
expect_stdout started

# 4. LocalCommand without a remote command: no marker (borg/plain ssh shape).
run -o LocalCommand="echo started" testserver-rns
expect_rc 0
expect_rnsh_used "nix no command"
expect_no_stdout started

# 5. OpenSSH -O check is answered locally and never reaches rnsh.
run -O check testserver-rns
expect_rc 1
expect_rnsh_unused "-O check"

# 6. Client -i/-p are dropped; the shim supplies its own identity.
run -i client-key -p 42069 borg@testserver-borg-rns:.
expect_rc 0
expect_rnsh_used "client -i/-p"
expect_no_rnsh_arg client-key
expect_no_rnsh_arg 42069
expect_rnsh_arg "$tmp/identity"

# 7. Missing runtime identity fails closed before any transport is started.
rm -f "$tmp/identity"
run borg@testserver-borg-rns:.
expect_rc 1
grep -Fq "ssh-rns: missing" "$tmp/err" || fail "missing-identity error not reported"
expect_rnsh_unused "missing identity"
cp "$RNS_FIXTURE/client.id" "$tmp/identity"

# 8. A *-rns host that is not in the ledger falls through to real ssh.
run unknown-rns
expect_rc 0
expect_ssh_used "unknown rns host"
expect_ssh_arg unknown-rns
expect_rnsh_unused "unknown rns host"
expect_no_stdout started

# 9. Nix master mode (-M) needs the marker even without `--`.
run -M testserver-rns
expect_rc 0
expect_rnsh_used "master"
expect_stdout started

# 10. Nix session mode (-S) must not print the marker.
run -S session testserver-rns -- nix-daemon
expect_rc 0
expect_rnsh_used "session"
expect_no_stdout started

# 11. `-o` value before `--` must not hide the remote command.
run -o SendEnv=FOO testserver-rns -- nix-daemon
expect_rc 0
expect_rnsh_used "SendEnv"
expect_stdout started

# 12. Bare positional without `--` is borg-style, not a nix marker.
run testserver-rns nix-daemon --stdio
expect_rc 0
expect_rnsh_used "bare positional"
expect_no_stdout started

echo "shim-matrix: ok (12 cases)"
