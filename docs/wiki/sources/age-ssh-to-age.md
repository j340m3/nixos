---
status: current (researched 2026-10-17)
source: https://github.com/Mic92/ssh-to-age (README + convert.go), https://age-encryption.org (age v1 format), getsops/sops PR #2009
topic: age key format, ed25519→X25519 derivation, ssh-to-age tool, ssh-key/age-recipient mismatch gotcha
---

# Source: age spec + Mic92/ssh-to-age

## age in one paragraph

`age` (age-encryption.org/v1) encrypts a file to one or more **X25519 recipients** (`age1...` bech32-encoded Montgomery Curve25519 points) with ChaCha20-Poly1305; the file key is wrapped per recipient with an **ephemeral-random** X25519 keypair, so wrapping the *same* recipient twice yields *different* wrapped blocks. Identities are `AGE-SECRET-KEY-1...` (the X25519 scalar).

## ssh-to-age conversion (Mic92/ssh-to-age, convert.go)

- **ed25519 only.** `UnsupportedKeyType = errors.New("only ed25519 keys are supported")` — RSA/ECDSA SSH keys cannot convert (age is Curve25519; rsa has no mapping). `ssh-to-pgp` is the RSA counterpart for GPG.
- Derivation is the standard Ed25519→X25519 birational map (Valsorda's "using ed25519 keys for encryption"):
  - public: Montgomery form of the Ed25519 point (`edwards25519.Point.BytesMontgomery()`), bech32-encoded with HRP `age` → `age1...`.
  - private: `sha512(seed)[:32]` (the same scalar RFC 8032 derives), uppercase bech32 `AGE-SECRET-KEY-1...`.
  - **Deterministic and one-way**: same SSH key ⇒ same age key, every time; the SSH private seed cannot be recovered from the age key.
- Usage: `ssh-to-age -i ~/.ssh/id_ed25519.pub` (pub→recipient), `ssh-to-age -private-key -i ~/.ssh/id_ed25519` (priv→identity); accepts batches from `ssh-keyscan`; passphrased keys via `-stdinpass`/`SSH_TO_AGE_PASSPHRASE` (OpenSSH `aes256-ctr`/`-cbc` ciphers only — re-encrypt newer-cipher copies with `ssh-keygen -p -Z aes256-ctr`).
- Security note (README): a derived age keyfile on disk bypasses the SSH key's passphrase *for decryption* — an unencrypted derived key is effectively a decryption copy of the host key.

## gotcha: ssh-recipient vs age-recipient (sops PR #2009, open as of 2026-02)

sops can build an **SSH identity** (from `SOPS_AGE_SSH_PRIVATE_KEY_FILE`/`sshKeyPaths`) which decrypts data wrapped to the raw `ssh-ed25519` recipient — but before PR #2009 it could **not** decrypt data wrapped to the `age1...` X25519 recipient derived from the same key (and vice versa: age identities don't unwrap ssh-format stanzas). Pick one encoding consistently: this repo consistently uses converted `age1...` recipients in `.sops.yaml` (values like `age1yd27...`), which sops-nix satisfies via its internal ssh-to-age conversion or `sops.age.keyFile`.

## Where this repo uses it

- Host recipients in `.sops.yaml` (`&server_*` keys) — for hosts on `sops.age.sshKeyPaths` these are `ssh-to-age` of the host ed25519 pub (e.g. mrpotatohead: `sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ]` in `hosts/headless/mrpotatohead/default.nix`).
- For hosts on `sops.age.keyFile` (pricklepants: `/var/lib/sops-nix/key.txt`) the recipient is the dedicated age key's pub (`age-keygen -y key.txt`), not ssh-derived.
- Some hosts carry **two** server keys in `.sops.yaml` (`server_woody` + `server_woody_ssh`, `server_rex` + `server_rex_ssh`) — a transition artifact of migrating between keyFile and ssh-derived provisioning; both must be preserved when re-encrypting (repo docs/secrets-101.md "all recipients" rule).
