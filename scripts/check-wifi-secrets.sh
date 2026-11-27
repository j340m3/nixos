#!/usr/bin/env bash
# Enforce the wifi secret contract (see modules/services/wifi.nix).
#
#   1. every sops.secrets."..." path declared by the wifi aspect exists in
#      secrets/shared.yaml and is encrypted (ENC[...]), not plaintext;
#   2. every host importing the wifi aspect is an age recipient of that file,
#      otherwise it cannot decrypt at boot.
#
# This never decrypts. Run scripts/check-wifi-secrets-live.sh for the
# operator-only value/length check.
#
# Run via `just check` and the pre-commit hook.
set -euo pipefail

root=${PWD}
module="$root/modules/services/wifi.nix"
sops_file="$root/secrets/shared.yaml"
sops_config="$root/.sops.yaml"

for f in "$module" "$sops_file" "$sops_config"; do
  if [ ! -f "$f" ]; then
    echo "FAIL  missing $f (run from the repo root)" >&2
    exit 1
  fi
done

fail=0
err() { printf 'FAIL  %s\n' "$*" >&2; fail=1; }

# Extract the literal secret paths declared by the aspect.
mapfile -t secrets < <(
  grep -oE 'sops\.secrets\."[^"]+"' "$module" \
    | sed -E 's/^sops\.secrets\."(.*)"$/\1/' \
    | sort -u
)
if [ "${#secrets[@]}" -eq 0 ]; then
  err "no literal sops.secrets.\"...\" declarations found in modules/services/wifi.nix"
fi

# Return the value of a slash-separated path from the encrypted YAML. The
# indentation stack keeps this working if the file is reformatted.
yaml_value() {
  local target=$1
  awk -v target="$target" '
    function trim(s) { sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s); return s }
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*$/ { next }
    {
      line = $0
      match(line, /^[[:space:]]*/)
      indent = RLENGTH
      rest = substr(line, indent + 1)
      if (rest !~ /^[^:]+:/) next
      key = rest
      sub(/:.*/, "", key)
      key = trim(key)
      while (top >= 0 && indents[top] >= indent) top--
      top++
      indents[top] = indent
      keys[top] = key
      cur = ""
      for (i = 0; i <= top; i++) cur = (i == 0 ? keys[i] : cur "/" keys[i])
      if (cur == target) {
        val = rest
        sub(/^[^:]+:[[:space:]]*/, "", val)
        print val
        exit
      }
    }
  ' "$sops_file"
}

for path in "${secrets[@]}"; do
  value=$(yaml_value "$path")
  if [ -z "$value" ]; then
    err "$path is missing from secrets/shared.yaml"
  elif [[ "$value" != ENC\[* ]]; then
    err "$path is not encrypted in secrets/shared.yaml (expected ENC[...])"
  fi
done

# Every host that imports the aspect must be able to decrypt the shared file.
while IFS= read -r file; do
  host=$(basename "$(dirname "$file")")
  key=$(sed -nE "s/.*&server_${host}[[:space:]]+(age1[0-9a-z]+).*/\1/p" "$sops_config" | head -1)
  if [ -z "$key" ]; then
    err "no &server_${host} age key in .sops.yaml"
  elif ! grep -qE "recipient:[[:space:]]*${key}([[:space:]]|$)" "$sops_file"; then
    err "secrets/shared.yaml does not list ${host} (${key}) as an age recipient"
  fi
done < <(
  grep -lE 'modules\.nixos\.wifi([^A-Za-z0-9_-]|$)' "$root"/modules/hosts/*/configuration.nix 2>/dev/null || true
)

if [ "$fail" -ne 0 ]; then
  echo "wifi secret contract violated; see modules/services/wifi.nix" >&2
  exit 1
fi
echo "ok    wifi secrets"
