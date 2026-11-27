set export

export SOPS_AGE_KEY := `rbw get age-key-nixos | xargs`
export AGE_PUBLIC_KEY := `rbw get age-key-nixos --field=username | xargs`

# --- secrets --------------------------------------------------------------

snano path: 
    sops edit $path

sops-refresh:
    sops refresh 

# Set (or rotate) a host's reticulum rpc_key (ADR-0017, audit F2): random
# 64-hex, stored under ["rpc_key"] in that host's reticulum.yaml. Creates the
# file if missing (sops encrypts it per .sops.yaml). For a brand-new host you
# must ALSO add the RNS identity key afterwards:
#   just snano secrets/hosts/<host>/reticulum.yaml   # add: identity: <base64>
# Usage: just rpc-key woody
rpc-key host:
    #!/usr/bin/env bash
    set -euo pipefail
    host="{{host}}"
    f="secrets/hosts/${host}/reticulum.yaml"
    key="$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n')"
    if ! [[ "$key" =~ ^[0-9a-f]{64}$ ]]; then
      echo "key generation failed" >&2; exit 1
    fi
    if [ -f "$f" ]; then
      # stdout = decrypted file, never print it
      sops --set "[\"rpc_key\"] \"$key\"" "$f" >/dev/null
      echo "[$host] rpc_key set in $f"
    else
      mkdir -p "$(dirname "$f")"
      printf 'rpc_key: %s\n' "$key" > "$f"
      sops -e -i "$f" >/dev/null
      echo "[$host] created $f with rpc_key"
      echo "[$host] NOTE: also add the RNS identity (key 'identity'): just snano $f"
    fi
    echo "Commit it: git add $f && git commit -m 'secrets: rpc_key for $host'"

# python3 + pyyaml, since the shell's python3 lacks yaml.
# The age key is read from $SOPS_AGE_KEY (set above from rbw); --age-key optional.
# Usage: just py3 scripts/publish-host-keys.py zurg --from-ssh zurg
py3 *args:
    nix-shell -p python3 python3Packages.pyyaml nebula --run "python3 {{ args }}"

# WireGuard peer CRUD, keyless: $SOPS_AGE_KEY (above) is used directly.
# Usage: just wg list | add <name> | show <name> | export <name> --out F |
#        update <name> [--rotate-psk] | delete <name> [--dry-run]
wg *args:
    nix-shell -p python3 python3Packages.pyyaml --run "python3 scripts/wireguard-peers.py {{ args }}"

# Full nebula root CA rotation (see docs/secrets-101.md): new root, re-signs
# every host cert, unifies the mesh roster. Dry-run by default; --yes applies
# and commits. Usage: just nebula-rotate           (dry-run)
#                    just nebula-rotate --yes      (apply + commit)
nebula-rotate *args:
    just py3 scripts/rotate-secrets.py nebula-root {{args}}

# --- nixos rebuilds -------------------------------------------------------

# Usage: just rebuild <host> [extra nixos-rebuild args]
rebuild host *args:
    nixos-rebuild switch --use-remote-sudo --flake .#{{host}} {{args}}

# Build without activating: just build <host>
build host *args:
    nixos-rebuild build --flake .#{{host}} {{args}}

# Stage the new config as next-boot default: just boot <host>
boot host *args:
    nixos-rebuild boot --use-remote-sudo --flake .#{{host}} {{args}}

# Test activation (reverts on reboot): just test <host>
test host *args:
    nixos-rebuild test --use-remote-sudo --flake .#{{host}} {{args}}

# --- checks & formatting --------------------------------------------------

# Enforce the protected-file policy: flake.nix tracked, flake.lock ignored.
check-protected:
    bash scripts/check-protected-files.sh

# Structural wifi secret check (no decryption; also a pre-commit hook).
check-wifi-secrets:
    bash scripts/check-wifi-secrets.sh

# Operator-only: decrypt the wifi secrets and validate their shape.
check-wifi-secrets-live:
    bash scripts/check-wifi-secrets-live.sh

# Skips hosts whose system differs from the current one (e.g. the aarch64
# uConsole on an x86_64 machine).
# Evaluate every declared host (no build) and enforce the protected-file policy.
check:
    #!/usr/bin/env bash
    set -uo pipefail
    system=$(nix eval --raw --impure --expr builtins.currentSystem)
    status=0
    if ! bash scripts/check-protected-files.sh; then
      status=1
    fi
    if ! bash scripts/check-wifi-secrets.sh; then
      status=1
    fi
    for dir in modules/hosts/*; do
      [ -f "$dir/flake-parts.nix" ] || continue
      host=$(basename "$dir")
      hostSystem=$(nix eval --no-write-lock-file --raw ".#nixosConfigurations.${host}.config.nixpkgs.hostPlatform.system" 2>/dev/null)
      if [ "$hostSystem" != "$system" ]; then
        echo "skip  $host ($hostSystem)"
        continue
      fi
      if nix eval --no-write-lock-file --raw ".#nixosConfigurations.${host}.config.system.build.toplevel.drvPath" >/dev/null 2>"/tmp/nixos-check-${host}.err"; then
        echo "ok    $host"
      else
        echo "FAIL  $host"
        cat "/tmp/nixos-check-${host}.err"
        status=1
      fi
    done
    if nix build --no-write-lock-file --no-link ".#checks.${system}.rns-static"; then
      echo "ok    rns-static"
    else
      echo "FAIL  rns-static"
      status=1
    fi
    exit $status

# Offline RNS/borg harness (fast, no VM): shim matrix plus two isolated rnsd
# instances running the real patched rnsh and borg over a loopback TCP link.
test-rns:
    #!/usr/bin/env bash
    set -euo pipefail
    root=$(mktemp -d "${TMPDIR:-/tmp}/rns-fast.XXXXXX")
    trap 'rm -rf "$root"' EXIT
    nix build --no-write-lock-file --out-link "$root/fixture" .#rns-test-fixture
    nix build --no-write-lock-file --out-link "$root/rnsh" .#rns-test-rnsh
    nix build --no-write-lock-file --out-link "$root/rnspy" .#rns-test-rnspython
    nix build --no-write-lock-file --out-link "$root/borg" .#rns-test-borg
    nix build --no-write-lock-file --out-link "$root/shim" .#rns-test-shim
    export RNS_FIXTURE=$(readlink -f "$root/fixture")
    export RNSH=$(readlink -f "$root/rnsh")/bin/rnsh
    export RNSPY=$(readlink -f "$root/rnspy")
    export BORG=$(readlink -f "$root/borg")/bin/borg
    export RNS_SHIM=$(readlink -f "$root/shim")/bin/ssh
    bash tests/rns/shim-matrix.sh
    bash tests/rns/link-test.sh

# Two-node VM gate: real shared modules, synthetic sops fixture, explicit TCP
# RNS link, end-to-end borg create/list plus the deny paths.
test-rns-vm:
    nix build --no-write-lock-file -L .#checks.x86_64-linux.rns-vm

# Format all tracked Nix files.
fmt:
    nix run .#formatter.x86_64-linux -- $(git ls-files '*.nix')

# Report formatting differences without writing (exit 1 if any).
fmt-check:
    nix run .#formatter.x86_64-linux -- --check $(git ls-files '*.nix')

# Check relative Markdown links (pending wiki pages are allowlisted).
docs-check:
    python3 scripts/docs-check.py
