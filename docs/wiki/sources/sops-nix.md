---
status: current (researched 2026-10-17)
source: https://github.com/Mic92/sops-nix (README + modules/sops/default.nix + pkgs/sops-install-secrets), issues #196, #390, #805
topic: sops-nix options, activation ordering, age key provisioning, /run/secrets mapping
---

# Source: Mic92/sops-nix

## What it does

Decrypts sops files **at NixOS activation time** (not eval, not runtime) into a tmpfs-like dir, one secret per file, declaratively owned/permed. Encrypted files can live in the Nix store without leaking (they are ciphertext). Atomic: new secrets go to a fresh `/run/secrets.d/<n>` directory, then `/run/secrets` is symlinked over.

## Key options (modules/sops/default.nix)

- `sops.defaultSopsFile`, `sops.defaultSopsFormat` — fallbacks for every secret.
- `sops.secrets.<name>` suboptions (exact defaults from source):
  - `key`: YAML key path looked up inside the sops file; **default = the attribute name** (dots/slashes = nesting, e.g. `"nebula/self_crt"` → `nebula: self_crt:`).
  - `sopsFile`: default `cfg.defaultSopsFile`; `sopsFileHash` (sha256, used for change detection/validation).
  - `format`: `yaml | json | binary | dotenv | ini`.
  - `path`: default **`/run/secrets/<name>`** (or `/run/secrets-for-users/<name>` with `neededForUsers`); a custom path replaces it.
  - `mode` default `0400`; `owner`/`group` (names; gid/uid fallbacks); `neededForUsers` bool.
  - `restartUnits` / `reloadUnits`: units restarted/reloaded when the decrypted value changes (uses `try-restart` / `try-reload-or-restart`, `--no-block` via systemctl).
  - `environment`, `package`, `validationPackage`.
- Age: `sops.age.keyFile` (e.g. `/var/lib/sops-nix/key.txt`), `sops.age.sshKeyPaths` (default: **ed25519 keys from `services.openssh.hostKeys`**, i.e. `/etc/ssh/ssh_host_ed25519_key`), `sops.age.generateKey`, `sops.age.plugins`.
- GPG: `sops.gnupg.home`, `sops.gnupg.sshKeyPaths` (default rsa keys; disable with `[]`).

## Activation ordering

- Default path: activation script `system.activationScripts.setupSecrets`, ordered after `specialfs`, `users`, `groups` → runs **after users/groups are created**, before most services.
- `neededForUsers = true` secrets install in `setupSecretsForUsers` **before** user creation → enables `users.users.<u>.hashedPasswordFile = config.sops.secrets.<x>.path`; such secrets can't have non-root owner/group.
- `sops.useSystemdActivation` (auto-on with systemd-sysusers/userborn): oneshot unit `sops-install-secrets.service` (`WantedBy=sysinit.target`, `Before=sysinit.target`, `RequiresMountsFor` key paths).

## Age key provisioning on a host

- `sshKeyPaths`: sops-install-secrets reads the SSH ed25519 host key(s), converts them to an age identity **with the same ed25519→X25519 logic as Mic92/ssh-to-age**, writes `/run/secrets.d/age-keys.txt` and decrypts with `SOPS_AGE_KEY_FILE` pointing there. Log line: `sops-install-secrets: Imported /etc/ssh/ssh_host_ed25519_key as age key with fingerprint age1...`. The recipient to put in `.sops.yaml` is `ssh-to-age < /etc/ssh/ssh_host_ed25519_key.pub`.
- `keyFile`: file must already exist on the host (provisioned out of band), unencrypted `AGE-SECRET-KEY-...`; `generateKey = true` creates it if missing (public half then still has to be added to `.sops.yaml` + `sops updatekeys` before anything decrypts).
- `keyFile` and `sshKeyPaths` can both be set; the *recipient set* in the file is what actually decides.

## Failure modes

- Wrong/missing host key → `Failed to decrypt '<file>': Error getting data key: 0 successful groups required, got 0`; sops verbose shows `no age identity found in "..." that could decrypt the data`. Activation fails; services depending on the secret don't start. Fix = get the host's actual recipient into the file (edit `.sops.yaml` rule, then `sops updatekeys` on that file) — the repo's `rotate-secrets.py age-key` automates the re-encrypt variant.
- Recipient added to `.sops.yaml` but file never re-encrypted (`sops updatekeys`) → same failure; the file's embedded recipient list is authoritative, not the rules file.
- Missing ssh key at activation (e.g. impermanence, first-boot) → `Cannot read ssh key ...: no such file` — set explicit empty `sshKeyPaths` if using `keyFile` only.
- Impermanence: the decryption key must be persisted and mounted early (`sops.age.keyFile = "/nix/persist/var/lib/sops-nix/key.txt"` or `fileSystems."/etc/ssh".neededForBoot = true`).
- sops ≥ 3.10 searches `$HOME/.ssh` for ssh keys → sops-nix sets `environment.HOME=/var/empty` during activation to silence warnings (issue #764).

## Not possible

Using secrets at Nix **eval time** (only activation); initrd secrets (bootloader installs before sops-nix runs; workaround `nixos-rebuild test` then `switch`).
