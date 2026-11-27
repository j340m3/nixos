#!/usr/bin/env bash
# Real-RNS process harness for the borg bridge.
#
# Two isolated rnsd instances (same host, distinct instance_name) talk over a
# loopback TCP interface. The listener is the exact rnsh command line from
# modules/services/rnsh-borg.nix, minus the runtime paths: forced command (-C),
# one allowed identity (-a), append-only, restrict-to-path. The client is the
# real borg with a BORG_RSH wrapper that execs the patched rnsh.
#
# Covers: accept + create/list, append-only deny, restrict-to-path deny,
# forced-command deny, allowlist deny, interrupted-transfer recovery, listener
# restart, and bounded no-route failure. The ssh shim itself is covered by
# tests/rns/shim-matrix.sh.
#
# The production unit uses `-b 900`; the harness raises the link bitrate so the
# security matrix finishes in seconds. The flag is otherwise identical.
set -euo pipefail

: "${RNS_FIXTURE:?RNS_FIXTURE must point at the synthetic fixture}"
: "${RNSH:?RNSH must point at the patched rnsh binary}"
: "${RNSPY:?RNSPY must point at the rns python env}"
: "${BORG:?BORG must point at the borg binary}"

fact() {
  sed -n "s/.*\"$1\": \"\\([0-9a-f]*\\)\".*/\\1/p" "$RNS_FIXTURE/facts.json"
}

client_hash=$(fact clientIdentityHash)
borg_dest=$(fact borgDestination)
[ -n "$client_hash" ] && [ -n "$borg_dest" ] || {
  echo "link-test: cannot read identities from $RNS_FIXTURE/facts.json" >&2
  exit 1
}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/rns-link.XXXXXX")
HOME=$(mktemp -d "${TMPDIR:-/tmp}/rns-home.XXXXXX")
export HOME
export PYTHONUNBUFFERED=1

serverpid=
clientpid=
listenerpid=
intpid=

cleanup() {
  set +e
  [ -n "$intpid" ] && kill -TERM -"$intpid" 2>/dev/null
  [ -n "$listenerpid" ] && kill "$listenerpid" 2>/dev/null
  [ -n "$serverpid" ] && kill "$serverpid" 2>/dev/null
  [ -n "$clientpid" ] && kill "$clientpid" 2>/dev/null
  wait 2>/dev/null
  rm -rf "$tmp" "$HOME"
}
trap cleanup EXIT

fail() {
  echo "link-test: FAIL: $*" >&2
  for f in "$tmp"/*.log "$HOME/.rnsh/logfile" "$HOME/.rnsh/logfile.initiator"; do
    [ -f "$f" ] || continue
    echo "--- $f ---" >&2
    tail -40 "$f" >&2
  done
  for f in "$tmp/forced.out" "$tmp/forced.err"; do
    [ -f "$f" ] || continue
    echo "--- $f ---" >&2
    tail -40 "$f" >&2
  done
  exit 1
}
ok() { echo "ok: $*"; }

# --- two isolated daemons on a loopback TCP link -------------------------
free_port() {
  "$RNSPY/bin/python3" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()'
}

port=$(free_port)
rpc=$("$RNSPY/bin/python3" -c 'import secrets; print(secrets.token_hex(32))')
# Unique per run: a stale rnsh from an earlier test that reused the fixed
# instance name would reconnect to the new rnsd with its old rpc_key and
# poison the shared instance ("digest received was wrong").
server_instance="rnstest-server-$RANDOM-$RANDOM"
client_instance="rnstest-client-$RANDOM-$RANDOM"
server_shared=$(free_port)
server_control=$(free_port)
client_shared=$(free_port)
client_control=$(free_port)

mkdir -p "$tmp/server" "$tmp/client" "$tmp/repo" "$tmp/data" "$tmp/cache"
cat >"$tmp/server/config" <<EOF
[reticulum]
  enable_transport = yes
  share_instance = yes
  instance_name = $server_instance
  shared_instance_port = $server_shared
  instance_control_port = $server_control
  rpc_key = $rpc
  panic_on_interface_error = no
  discover_interfaces = no
[logging]
  loglevel = 7
[interfaces]
  [[Test Link]]
    type = TCPServerInterface
    enabled = yes
    listen_ip = 127.0.0.1
    listen_port = $port
EOF
cat >"$tmp/client/config" <<EOF
[reticulum]
  enable_transport = no
  share_instance = yes
  instance_name = $client_instance
  shared_instance_port = $client_shared
  instance_control_port = $client_control
  rpc_key = $rpc
  panic_on_interface_error = no
  discover_interfaces = no
[logging]
  loglevel = 7
[interfaces]
  [[Test Link]]
    type = TCPClientInterface
    enabled = yes
    target_host = 127.0.0.1
    target_port = $port
EOF

"$RNSPY/bin/rnsd" -v --config "$tmp/server" >"$tmp/server.log" 2>&1 &
serverpid=$!
"$RNSPY/bin/rnsd" -v --config "$tmp/client" >"$tmp/client.log" 2>&1 &
clientpid=$!
sleep 3

wait_path() {
  local dest=$1 i
  for i in $(seq 1 30); do
    if timeout 3 "$RNSPY/bin/rnpath" "$dest" --config "$tmp/client" >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  return 1
}

start_listener() {
  ( cd "$tmp/repo" && exec "$RNSH" -v --rnsconfig "$tmp/server" -l -b 900000 -C \
      -i "$RNS_FIXTURE/borg.id" -a "$client_hash" -- \
      "$BORG" serve --append-only --restrict-to-path "$tmp/repo" ) \
    >"$tmp/listener.log" 2>&1 &
  listenerpid=$!
}

"$BORG" init --encryption=none "$tmp/repo" >"$tmp/init.log" 2>&1 || fail "borg init"
start_listener
wait_path "$borg_dest" || fail "path to borg destination did not resolve"

cat >"$tmp/borg-rsh-client" <<EOF
#!/bin/sh
exec "$RNSH" -v --rnsconfig "$tmp/client" -i "$RNS_FIXTURE/client.id" "$borg_dest"
EOF
chmod +x "$tmp/borg-rsh-client"

export BORG_REPO="borg@testserver-borg-rns:."
export BORG_RSH="$tmp/borg-rsh-client"
export BORG_CACHE_DIR="$tmp/cache"
export BORG_UNKNOWN_UNENCRYPTED_REPO_ACCESS_IS_OK=yes
export BORG_RELOCATED_REPO_ACCESS_IS_OK=yes

echo hello >"$tmp/data/hello"

# --- accept -------------------------------------------------------------
timeout 90 "$BORG" create ::archive1 "$tmp/data" >"$tmp/create1.log" 2>&1 \
  || fail "borg create over RNS"
list=$("$BORG" list --short 2>"$tmp/list1.err") || fail "borg list over RNS"
grep -Fxq archive1 <<<"$list" || fail "archive1 missing from borg list"
ok "accept: borg create + list"

# --- append-only --------------------------------------------------------
# borg's append-only mode protects the segment files, not archive metadata:
# deleting an archive is explicitly allowed. The repository destroy is the
# operation the server must refuse.
if timeout 90 "$BORG" delete --force >"$tmp/delete.log" 2>&1; then
  fail "append-only repository allowed a repository destroy"
fi
grep -Fi "append-only" "$tmp/delete.log" || fail "append-only rejection missing"
list=$("$BORG" list --short 2>"$tmp/list2.err") || fail "borg list after denied destroy"
grep -Fxq archive1 <<<"$list" || fail "denied destroy removed archive1"
ok "deny: append-only repository destroy"

# --- restrict-to-path ---------------------------------------------------
mkdir -p "$tmp/outside"
if timeout 90 env BORG_REPO="borg@testserver-borg-rns:$tmp/outside" \
    "$BORG" list >"$tmp/outside.log" 2>&1; then
  fail "restrict-to-path allowed a repo outside $tmp/repo"
fi
ok "deny: restrict-to-path"

# --- forced command (-C) ------------------------------------------------
# stdin must be a pipe, not /dev/null: rnsh registers fd 0 with epoll, and
# epoll refuses regular files with EPERM.
set +e
printf '' | timeout 30 "$RNSH" -v -m --rnsconfig "$tmp/client" -i "$RNS_FIXTURE/client.id" \
  "$borg_dest" -- echo pwned >"$tmp/forced.out" 2>"$tmp/forced.err"
forced_rc=$?
set -e
[ "$forced_rc" -ne 0 ] || fail "forced-command listener accepted a remote command"
[ "$forced_rc" -ne 124 ] || fail "forced-command rejection did not close the session"
! grep -Fq pwned "$tmp/forced.out" || fail "forced-command listener ran the remote command"
grep -Fq "Remote command line not allowed by listener" "$tmp/forced.out" \
  || fail "forced-command rejection missing from client output"
ok "deny: forced command (-C)"

# --- allowlist ----------------------------------------------------------
# A direct rnsh intruder keeps the rejection reason observable; borg would
# bury it in a protocol error.
set +e
printf '' | timeout 30 "$RNSH" -v -m --rnsconfig "$tmp/client" -i "$RNS_FIXTURE/intruder.id" \
  "$borg_dest" >"$tmp/intruder.out" 2>"$tmp/intruder.err"
intruder_rc=$?
set -e
[ "$intruder_rc" -ne 0 ] || fail "allowlist accepted the intruder identity"
! grep -Fq archive1 "$tmp/intruder.out" || fail "intruder read the archive list"
grep -Fq "Identity not allowed" "$tmp/intruder.out" \
  || fail "allowlist rejection missing from client output"
ok "deny: allowlist (intruder identity)"

# --- interrupted transfer ----------------------------------------------
dd if=/dev/urandom of="$tmp/data/big" bs=1M count=32 status=none
setsid timeout 90 "$BORG" create ::interrupted "$tmp/data/big" \
  >"$tmp/interrupted.log" 2>&1 &
intpid=$!
sleep 2
kill -TERM -"$intpid" 2>/dev/null || true
wait "$intpid" 2>/dev/null || true
intpid=
sleep 2
list=$(timeout 90 "$BORG" list --short 2>"$tmp/list3.err") \
  || fail "repository unusable after interrupted transfer"
grep -Fxq archive1 <<<"$list" || fail "archive1 lost after interrupted transfer"
timeout 90 "$BORG" create ::recovered "$tmp/data/hello" >"$tmp/recovered.log" 2>&1 \
  || fail "borg create after interrupted transfer"
list=$("$BORG" list --short 2>"$tmp/list4.err") || fail "borg list after recovery"
grep -Fxq recovered <<<"$list" || fail "recovered archive missing"
ok "recover: interrupted transfer"

# --- listener restart ---------------------------------------------------
kill "$listenerpid" 2>/dev/null || true
wait "$listenerpid" 2>/dev/null || true
listenerpid=
kill "$serverpid" 2>/dev/null || true
wait "$serverpid" 2>/dev/null || true
serverpid=
sleep 2
"$RNSPY/bin/rnsd" -v --config "$tmp/server" >"$tmp/server-restart.log" 2>&1 &
serverpid=$!
sleep 2
start_listener
wait_path "$borg_dest" || fail "path did not recover after listener restart"
list=$(timeout 90 "$BORG" list --short 2>"$tmp/list5.err") \
  || fail "borg list after listener restart"
grep -Fxq archive1 <<<"$list" || fail "archive1 missing after restart"
ok "recover: listener restart"

# --- bounded no-route failure ------------------------------------------
random_dest=$("$RNSPY/bin/python3" -c 'import secrets; print(secrets.token_hex(16))')
set +e
timeout 10 "$RNSPY/bin/rnpath" "$random_dest" --config "$tmp/client" \
  >"$tmp/noroute.log" 2>&1
noroute_rc=$?
set -e
[ "$noroute_rc" -ne 0 ] || fail "no-route destination unexpectedly resolved"
ok "fail: no-route bounded (rc=$noroute_rc)"

echo "link-test: ok (8 cases)"
