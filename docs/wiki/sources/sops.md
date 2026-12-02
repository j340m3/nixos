---
status: current (researched 2026-10-17)
source: https://github.com/getsops/sops and https://getsops.io/docs/reference/ (SOPS reference, 2026-06 snapshot), plus aes/cipher.go @ main
topic: sops file format, key backends, updatekeys vs rotate, IV semantics
---

# Source: getsops/sops (README + docs reference + cipher source)

## File format (YAML/JSON/ENV/INI as value trees)

Leaf values are encrypted; keys stay plaintext. Values become:

```
ENC[AES256_GCM,data:<b64 ciphertext>,iv:<b64 32-byte IV>,tag:<b64 16-byte tag>,type:<str|int|float|bool|bytes|time|comment>]
```

- Cipher: AES-256-GCM with a random **256-bit (32-byte) IV per value** (unusual — standard GCM uses 12; sops uses `NewGCMWithNonceSize(aes, 32)`, `nonceSize = 32` in `aes/cipher.go`). Tag = 16 bytes.
- AAD (GCM additional data) = the concatenated key path of the value → a ciphertext is bound to its position in the tree. Keys are never encrypted.
- One random 32-byte **data key** per file encrypts all values. The data key is wrapped ("master key") per recipient and stored in the `sops:` metadata tree under `sops.age[].enc` / `sops.pgp[].enc` / `sops.kms[].enc` etc.
- Metadata tree: `sops.{age,pgp,kms,gcp_kms,azure_kv,hc_vault,hckms}` lists (each entry: backend id + `enc` wrapped data key), `mac`, `lastmodified`, `version`, selection options like `unencrypted_suffix` (default `_unencrypted`).
- `sops.mac`: SHA-512 over the plaintext values, encrypted with the data key, **with `lastmodified` as AAD** → mac always changes on every save (fresh IV too, since its AAD changed). Never a forensic signal.
- Values whose key ends in `_unencrypted` stay plaintext (this repo: none of the host files use it).

## The IV stash (critical for blob comparison)

From `aes/cipher.go` (`Cipher.stash`, verbatim comment): *"stash is a map that stores IVs for reuse, so that the ciphertext doesn't change when decrypting and reencrypting the same values."*

- Stash key = `{plaintext, additionalData}` (i.e. value + key path), **not** the key.
- `Decrypt` populates the stash with each value's original IV; `Encrypt` reuses a stashed IV when `(plaintext, aad)` was seen in the **same process**, else generates a fresh random IV.
- Consequence: within one sops process (`sops edit`, `sops rotate`, `sops updatekeys`), a value whose plaintext is unchanged keeps its original IV even when the **data key changes** (rotate) or is reused (edit/updatekeys). Two independent `sops -e` runs on identical plaintext (fresh process, empty stash) produce **different** random IVs.

## updatekeys vs rotate

| op | master keys | data key | value ciphertext |
|---|---|---|---|
| `sops updatekeys <file>` | re-wrapped to match `.sops.yaml` rules | **kept** | unchanged values keep IV+data+tag (stash, same key); MAC recomputed |
| `sops rotate -i` / `-r` | kept, or `--add-age`/`--rm-age` etc. | **new random** | re-encrypted: same IVs for unchanged values (stash), new data/tag |

Both re-save `lastmodified`+`mac`. Editing keys in-place via `sops edit` keeps the existing data key (docs warn to `-r` after removing a key — otherwise past holders keep access). Order on compromise: fix `.sops.yaml` → `updatekeys` → `rotate` → then rotate the underlying credentials; git history keeps old-recipient copies forever.

## Key backends

- **age** (this repo): native `age1...` X25519 recipients; **SSH `ssh-ed25519` keys usable directly as identities/recipients since 3.10**; plugins (`age-plugin-yubikey`); post-quantum `age1pq1...` since 3.12. Identity sources: `SOPS_AGE_KEY` (raw), `SOPS_AGE_KEY_FILE`, `SOPS_AGE_KEY_CMD`, `~/.config/sops/age/keys.txt` default.
- **PGP/GnuPG** (fingerprint recipients), **AWS/GCP/Huawei KMS**, **Azure Key Vault**, **HashiCorp Vault transit**. Key groups + `shamir_threshold` split the data key.

## `.sops.yaml` rules

Looked up from cwd upward (must be `.sops.yaml`); `path_regex` (first match wins), single key group or `key_groups` (+ `shamir_threshold`); CLI/`SOPS_AGE_RECIPIENTS` override the config. Creation rules apply on **creation**; existing files need `sops updatekeys` to sync recipients.

## Failure strings (verified in sops-nix issue #390 output)

```
Failed to get the data key required to decrypt the SOPS file.
Group 0: FAILED
  age1...: FAILED
    - | no age identity found in "<keys file>" that could decrypt the data
Recovery failed because no master key was able to decrypt the file.
```

sops-nix's `sops-install-secrets` surfaces the same as: `Failed to decrypt '<store-path>': Error getting data key: 0 successful groups required, got 0`.
