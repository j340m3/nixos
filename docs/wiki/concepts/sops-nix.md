---
status: current (researched 2026-10-17)
sources: sources/sops.md, sources/sops-nix.md, sources/age-ssh-to-age.md, sources/rbw.md; repo: modules/common/sops.nix, modules/nebula.nix, modules/common/ssh-identities.nix, modules/common/distributed-builds.nix, scripts/rotate-secrets.py, scripts/publish-host-keys.py, Justfile, .sops.yaml, docs/secrets-101.md, docs/adr/0004, docs/adr/0006
topic: sops + sops-nix end to end as used in this repo
---

# sops-nix end to end (this repo)

## Inventory (file names only — everything here is ciphertext or public metadata)

- `secrets/shared.yaml` — `sops.defaultSopsFile` for every secret without an explicit `sopsFile` (wifi, telegram, fritz-exporter, paperless, radicle priv on some hosts…); recipient rule `secrets/[^/]+` includes **all host keys + 3 admin keys**.
- `secrets/hosts/<host>/secrets.yaml` — per-host file (10 hosts incl. `bully` which routes to `server_zurg` per `.sops.yaml`). Carries `nebula/{self_crt,self_key}`, `ssh.key`/`<label>.key` identity privs, `remotebuild/{key,pub}`, `radicle/private` etc. Recipients = 3 admin keys + that host's server key.
- `secrets/services/{immich,nextcloud,paperless,postgres,wireguard}/` — service-scoped files (yaml/json/ini).
- `secrets/users/<u>/rclone.ini` — per-user material.
- `secrets/common/ssh/<host>/<label>.pub` — **committed plaintext pubs** (ADR-0006), read at eval by `lib.fileContents`; privs live in the host's sops file under `<label>.key`.
- `.sops.yaml` (repo root) — `keys:` anchors (3 admin: `admin_jerome`, `bw_jerome`, `bw_age_jerome`; per-host `server_*`; some hosts have a transition pair like `server_woody` + `server_woody_ssh`) and `creation_rules` per path regex.

## File format as it lands in these files

Every leaf: `ENC[AES256_GCM,data:…,iv:…,tag:…,type:str]` (AES-256-GCM, 32-byte IV per value, 16-byte tag, key-path as AAD). The `sops:` metadata tree holds, per entry in `sops.age[]`, the **wrapped data key** as a PEM-ish `enc: -----BEGIN AGE ENCRYPTED FILE-----` blob (age X25519 wrap, randomized — never comparable between files) plus the public `recipient: age1…`. Also `mac` (SHA-512 over plaintexts, encrypted with the data key, `lastmodified` as AAD), `lastmodified`, `version`, `unencrypted_suffix: _unencrypted`. See [sources/sops.md](../sources/sops.md) and [concepts/encrypted-blob-forensics.md](encrypted-blob-forensics.md) for what metadata diffs can/cannot prove.

## sopsFile → /run/secrets mapping (the part the nebula incident hinged on)

`sops.secrets."<name>"` → `path` default **`/run/secrets/<name>`**; the `key` looked up inside the sops file defaults to `<name>` with `.`/`/` as nesting. Overriding `sopsFile` changes only *which encrypted file* supplies that key. So in `modules/nebula.nix`:

| declaration | sopsFile | key in file | path | owner/mode | hooks |
|---|---|---|---|---|---|
| `sops.secrets."nebula/ca_crt"` | default → `secrets/shared.yaml` | `nebula/ca_crt` | `/etc/nebula/ca.crt` (override) | nebula-mesh, 0400 | restart `nebula@mesh.service` |
| `sops.secrets."nebula/self_crt"` | `secrets/hosts/${hostName}/secrets.yaml` | `nebula/self_crt` | `/etc/nebula/self.crt` | nebula-mesh | restart `nebula@mesh.service` |
| `sops.secrets."nebula/self_key"` | same per-host file | `nebula/self_key` | `/etc/nebula/self.key` | nebula-mesh | restart `nebula@mesh.service` |

- `config.networking.hostName` is interpolated **at eval time** — per-host files map host-by-host, so a file copied between host dirs silently serves the wrong host's identity (the 2026-10 mrpotatohead↔buzz incident; see encrypted-blob-forensics).
- No sopsFile ⇒ `secrets/shared.yaml` (`modules/common/sops.nix:8`): e.g. `modules/wifi.nix` (`wifi/phone/psk`), `modules/common/update.nix` (`telegram/bot_token`), `modules/common/rate_limiting_avoidance.nix`.
- Other consumers: `modules/common/distributed-builds.nix` (`remotebuild/key`,`remotebuild/pub` → `/root/.ssh/remotebuild`), `modules/common/ssh-identities.nix` (`ssh.key` as `security.ssh.hostKeys` path — only when the secret exists, `mkIf`), `modules/wireguard.nix`, `modules/borg-server.nix` via `BORG_RSH="ssh -i <path>"`.

## Host key provisioning (who can decrypt what)

- **ssh-derived** (`sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ]`, e.g. mrpotatohead since 2026-07 commit `2208845 "switching to host ssh key"`): sops-install-secrets converts the host's ed25519 ssh key to an age identity (same math as ssh-to-age) into `/run/secrets.d/age-keys.txt` at activation. Recipient in `.sops.yaml` = `ssh-to-age < /etc/ssh/ssh_host_ed25519_key.pub`. Re-encrypting the file with the host key as the *only* recipient (the rotate script's `age-key` path) makes the file undecryptable by everyone but that host — admin keys get dropped unless re-added.
- **keyFile** (`sops.age.keyFile = "/var/lib/sops-nix/key.txt"`, pricklepants): out-of-band provisioned age key; recipient = its `age-keygen -y` pub.
- Both sources coexist; the **file's embedded recipient list** (visible in `sops.age[].recipient`) is authoritative — `.sops.yaml` rules only matter at creation/`updatekeys`.
- Impermanence hosts: `modules/persistence.nix:55` points `sops.age.sshKeyPaths` at `/nix/persist/etc/ssh/ssh_host_ed25519_key` and persists `/etc/ssh` (`neededForBoot`).
- Wrong key ⇒ activation fails: `Error getting data key: 0 successful groups required, got 0` / sops: `no age identity found in "…" that could decrypt the data` (sources/sops-nix.md).

## neededForUsers, restart hooks

`neededForUsers = true` → decrypted to `/run/secrets-for-users/` before user creation (for `hashedPasswordFile`; owner must be root). `restartUnits = [ "nebula@mesh.service" ]` on the three nebula secrets re-fires the unit when the decrypted value changes; `reloadUnits` is the gentler sibling.

## Laptop (operator) flow

1. Justfile exports `SOPS_AGE_KEY = rbw get age-key-nixos` (age **secret** key from Bitwarden password field) and `AGE_PUBLIC_KEY = … --field username` (pub from username field) — sources/rbw.md.
2. Edit: `just snano secrets/...` = `sops edit <path>` (existing-file recipients come from the file's own metadata; no `.sops.yaml` interaction).
3. Scripts: `just py3 scripts/<x>.py …` = `nix-shell -p python3 python3Packages.pyyaml` (shell python lacks yaml).

## Rotation workflow (scripts/rotate-secrets.py)

All three subcommands: read recipients **from the encrypted file's public metadata** (`read_recipients`: parse `sops.age[].recipient` with pyyaml — no decryption needed), decrypt with `--age-key` file or `$SOPS_AGE_KEY`, mutate the YAML tree, `data.pop("sops")` + re-encrypt via a **temporary `.sops.yaml`** staged in `SOPS_CONFIG` (sops 3.x refuses `sops -e` without creation rules), atomic write (`os.replace`), decrypt-and-verify round trip.

- `age-key <host>` — new age pair via `age-keygen`; re-encrypts the host file with **only** the new recipient (old key loses access; git history still holds old-recipient blobs — treat as exposed past data). Leaves the new keyfile as a deploy artifact: copy to host's `sops.age.keyFile` (or its ssh-key equivalent changes), rebuild, verify `sops -d`, rm.
- `identity <host> <label>` — new ssh-ed25519 pair; replaces `<label>.key` in the host file **preserving all recipients**; writes pub to `secrets/common/ssh/<host>/<label>.pub`. Idempotent consumer wiring: knownHosts (`ssh-identities.nix`), borg server (`authorizedKeysAppendOnly` via `lib.fileContents`).
- `nebula-cert <host> --ca-cert --ca-key` — `nebula-cert keygen` + `sign -name <host> -networks <cidr>` with operator-held CA copies; replaces `nebula/self_key`+`nebula/self_crt`; rebuild. CA itself (`nebula/ca_crt`) is shared and rarely rotates.
- `scripts/publish-host-keys.py` — bootstraps host identity: reads `/etc/ssh/ssh_host_ed25519_key` over ssh (sudo, port 42069 default) or a local `--priv`; pub → `secrets/common/ssh/<host>/<label>.pub`, priv → host sops file (`label.replace(":", "/")` → nested key); no-op if already stored. Requires a local `--age-key` or `$SOPS_AGE_KEY`; never fetches keys over the network.

Multi-recipient files need **all** identities concatenated in `--age-key`/`$SOPS_AGE_KEY` or re-encryption drops the others (docs/secrets-101.md; both scripts read the recipient list precisely so it can be re-supplied).

## Gotchas

- Per-secret `sopsFile` + eval-time `hostName` interpolation: the blob↔host binding is invisible at eval — only blob forensics or decryption reveals a copied file.
- Age key rotation via the script breaks any *other* consumer of the old recipient (e.g. a host file that had the host key + admin keys will end up admin-less).
- `sops updatekeys` after changing `.sops.yaml` is still required when not using the scripts.
- Secrets can't be read at Nix eval time; pubs are therefore committed plaintext (ADR-0006).
