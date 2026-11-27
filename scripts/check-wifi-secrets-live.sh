#!/usr/bin/env bash
# Operator-only companion to check-wifi-secrets.sh: decrypt the wifi secrets
# and validate their shape. Requires SOPS_AGE_KEY (the Justfile exports it
# from rbw). Never prints a secret value.
#
# Run via `just check-wifi-secrets-live`.
set -euo pipefail
export LC_ALL=C

root=${PWD}
module="$root/modules/services/wifi.nix"
sops_file="$root/secrets/shared.yaml"

if [ ! -f "$module" ] || [ ! -f "$sops_file" ]; then
  echo "FAIL  run from the repo root" >&2
  exit 1
fi
if [ -z "${SOPS_AGE_KEY:-}" ]; then
  echo "FAIL  SOPS_AGE_KEY is not set (run via 'just check-wifi-secrets-live')" >&2
  exit 1
fi

fail=0
err() { printf 'FAIL  %s\n' "$*" >&2; fail=1; }

mapfile -t secrets < <(
  grep -oE 'sops\.secrets\."[^"]+"' "$module" \
    | sed -E 's/^sops\.secrets\."(.*)"$/\1/' \
    | sort -u
)
if [ "${#secrets[@]}" -eq 0 ]; then
  err "no literal sops.secrets.\"...\" declarations found in modules/services/wifi.nix"
fi

for path in "${secrets[@]}"; do
  field=${path##*/}
  extract=$(printf '%s' "$path" | awk -F/ '{ out = ""; for (i = 1; i <= NF; i++) out = out "[\"" $i "\"]"; print out }')

  if ! value=$(sops -d --extract "$extract" "$sops_file"); then
    err "$path could not be decrypted"
    continue
  fi

  if [ -z "$value" ]; then
    err "$path is empty"
    continue
  fi
  case "$value" in
    *$'\n'*)
      err "$path contains a newline"
      continue
      ;;
  esac

  case "$field" in
    ssid)
      if [ "${#value}" -lt 1 ] || [ "${#value}" -gt 32 ]; then
        err "$path has SSID length ${#value} (want 1-32 bytes)"
      fi
      ;;
    psk)
      if { [ "${#value}" -ge 8 ] && [ "${#value}" -le 63 ]; } || { [ "${#value}" -eq 64 ] && [[ "$value" =~ ^[0-9a-fA-F]{64}$ ]]; }; then
        :
      else
        err "$path has PSK length ${#value} (want 8-63 chars or 64 hex)"
      fi
      ;;
    *)
      err "$path has unknown field '${field}' (want ssid or psk)"
      ;;
  esac
done

if [ "$fail" -ne 0 ]; then
  echo "wifi secret values failed validation; see secrets/shared.yaml" >&2
  exit 1
fi
echo "ok    wifi secrets (decrypted)"
