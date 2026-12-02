# Secrets 101

This repo uses [sops-nix](https://github.com/Mic92/sops-nix) with [age](https://github.com/FiloSottile/age) for secret management. The helper scripts live in `scripts/` and are invoked via the `Justfile`.

## Key concepts

- **Age keys**: Each host has its own sops age key (stored on the host as `sops.age.keyFile`). Public keys/recipients are tracked in `secrets/.sops.yaml` (or per-host rules) so that only authorized hosts/keys can decrypt.
- **Secrets layout**: Host-specific secrets live under `secrets/hosts/<host>/secrets.yaml` (encrypted). Shared/common assets (like published SSH pubkeys) live under `secrets/common/`.
- **Never commit private keys**: Private SSH keys, age private keys, or decrypted secrets must never be committed. Only public keys/metadata may be committed.
- **Recipients preserved**: When rotating/re-encrypting with the helper scripts, existing age recipients are preserved. If a file has multiple recipients, you must provide **all** of them (e.g. concatenate age identities) via `--age-key` or ensure `$SOPS_AGE_KEY` contains them.

## Workflow helpers

The Justfile sets `SOPS_AGE_KEY` from `rbw get age-key-nixos` and `AGE_PUBLIC_KEY` from the RBW entry. The `py3` recipe runs Python with `pyyaml` in a `nix-shell`.

### From the dev machine (and agents)

The admin age identity lives in Bitwarden, entry `age-key-nixos`: the password
field is the secret identity (`AGE-SECRET-KEY-…`), the username field is the
public recipient (`age1…`). `rbw` is installed and configured; there is no key
file on the dev machine.

`just` exports the identity for every recipe, so `just snano <path>`,
`just wg <subcommand>` and `just py3 <script>` work without extra setup. For a
raw sops invocation outside the Justfile, expand it the same way:

```bash
SOPS_AGE_KEY="$(rbw get age-key-nixos | xargs)" sops -d secrets/hosts/woody/secrets.yaml >/dev/null
```

Rules for scripted/agent use:

- prefer the purpose-built tools (`just wg …`, `scripts/rotate-secrets.py`,
  `scripts/publish-host-keys.py`) over decrypt-edit-reencrypt by hand;
- never echo the key, put a secret value in argv, or leave plaintext in the
  repo or `/tmp`;
- `just wg add` prints the generated client config (private key included) to
  stdout — redirect it to a `0600` file outside the repo and do not print it;
- if `rbw` is locked it prompts through pinentry; a headless session should ask
  the operator to unlock, not bypass the agent.

### Publish host SSH identity

`scripts/publish-host-keys.py` bootstraps a host's declarative SSH identity:
- Writes the host's ed25519 SSH pub to `secrets/common/ssh/<host>/<label>.pub` (committed, consumed by `modules/system/ssh-identities.nix`).
- Stores the matching priv as `<label>.key` in the host's `secrets/hosts/<host>/secrets.yaml` (encrypted). Default label is `ssh`.

Usage examples (via Justfile):
```bash
# Read live key via SSH (runs sudo remotely by default)
just py3 scripts/publish-host-keys.py zurg --from-ssh zurg

# Read from local priv file
just py3 scripts/publish-host-keys.py pricklepants --priv /tmp/pricklepants-borg --age-key /path/to/age-keys.txt --label borg:pricklepants
```

Key args: `--from-ssh <target>`, `--priv <file>`, `--age-key <file>` (local copy; never fetched over SSH), `--label <label>`, `--sops-file <path>`, `--pub-out <dir>`, `--ssh-port <port>`, `--no-sudo`. If `--age-key` is omitted, `$SOPS_AGE_KEY` is used.

After running: rebuild the host to pick up `services.openssh.hostKeys` (e.g. `nixos-rebuild --use-remote-sudo -H <host> switch`). Re-running with the same key is idempotent.

### Rotate secrets/keys

`scripts/rotate-secrets.py` rotates age keys, identity keys, or nebula certs for a host.

**Rotate a host's sops age key:**
```bash
just py3 scripts/rotate-secrets.py age-key pricklepants --age-key <current age key>
```
1. Generates a new age keypair.
2. Re-encrypts the host's `secrets.yaml` with **only** the new recipient.
3. Prints a deploy checklist. Move the new age key to the host's `sops.age.keyFile`, rebuild, verify with `sops -d`, then remove the temp new key.

**Rotate an identity key (SSH host/build/borg key):**
```bash
just py3 scripts/rotate-secrets.py identity zurg ssh --age-key <host age key>
```
1. Generates a new SSH keypair.
2. Replaces `<label>.key` and `<label>.pub` in the host's sops file (preserving all existing age recipients).
3. Writes the pub to `secrets/common/ssh/<host>/<label>.pub`.

**Rotate the host's nebula cert:**
```bash
just py3 scripts/rotate-secrets.py nebula-cert pricklepants --ca-cert <local ca.crt> --ca-key <local ca.key> --age-key <host age key>
```
Generates a new nebula keypair and signs it with the operator-supplied CA (`--networks` CIDR defaults to `10.0.0.0/24`), then replaces `nebula.self_key`/`nebula.self_crt` in the host's sops file. The CA cert itself (`nebula.ca_crt`) is shared and rarely rotates — if it does, every host cert gets re-signed and redistributed.

Common args for `rotate-secrets.py`: `--age-key` (local copy of the host's current sops age keyfile), `--sops-file <path>` (override the secrets.yaml path), `--networks <cidr>`.

**Rotate the root CA (full mesh rotation):**
```bash
just nebula-rotate           # dry-run: prints IPs, diffs, cert previews
just nebula-rotate --yes     # apply + one atomic commit (no push)
```
Generates a brand-new root CA whose private key exists only in a temp dir and
is destroyed in the same run (enlisting another host later therefore means
re-running this rotation — by design, no long-lived CA key exists anywhere).
It then re-signs cert+key for every host that has a
`secrets/hosts/<h>/secrets.yaml` (10y validity, `IsCA=false`, IP from
`modules/global/_constants.nix`, lowest free address allocated when missing), rewrites
`nebula/ca_crt` in `secrets/shared.yaml` (old root dropped — hard cutover) and
unifies the mesh roster: the per-host `hosts.<name>/ip/nebula` entries move out
of `shared.yaml` into `constants.nix`, which additionally gains a `monitor`
flag per host for peerpatrol (`peerpatrol.nix` + the
`per-system.nix` count assert are rewritten in the same pass), and zurg joins
the mesh (nebula + sops aspect imports). After it, rebuild every mesh host,
lighthouses first; hosts that were offline pick their certs up on the next
rebuild.

Staged variant for fleet-wide rebuilds that cannot happen in one go:
```bash
just nebula-rotate --transition
# ... rebuild everything, then prune the old root from the bundle:
just nebula-rotate --retire-old-ca --yes
```
`--transition` keeps the old CA valid (nebula accepts concatenated CA certs)
during the rollout; `--retire-old-ca` shrinks `nebula/ca_crt` back to the
single root currently in use (the newest cert in the bundle) without
generating anything.

## Safety rules
- Use local copies of age keys (`--age-key`); the scripts do not fetch them over the network.
- If a secrets file has multiple age recipients, ensure your `--age-key` file contains **all** of them (concatenated) so re-encryption preserves every recipient.
- sops 3.x requires creation rules; the scripts auto-generate a temporary `.sops.yaml` listing the recipients to preserve.
- Edit secrets with `just snano <path>` (which runs `sops edit ...`).
