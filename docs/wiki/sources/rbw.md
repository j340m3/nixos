---
status: current (researched 2026-10-17)
source: https://github.com/doy/rbw README + https://crates.io/crates/rbw (v1.15.0)
topic: rbw — unofficial Bitwarden CLI used for the laptop-side sops age key
---

# Source: rbw (doy/rbw — unofficial Bitwarden CLI)

## Model

Stateful agent design (unlike the official Bitwarden CLI): `rbw-agent` holds the decrypted vault keys in memory like ssh-agent/gpg-agent; commands auto-login/auto-unlock as needed. Explicit commands: `rbw login`, `rbw unlock`, `rbw lock`, `rbw purge` (logout), `rbw sync`, `rbw stop-agent`. Profiles via `RBW_PROFILE`.

## Commands this repo's Justfile relies on

- `rbw get <name>` — prints the entry's **password** field to stdout (auto-unlocks).
- `rbw get <name> --field username` — any stored or custom field (`username`, `totp`, notes, custom fields).
- `rbw get --full <name>` / `--raw` (JSON) for the whole entry.

## How this repo uses it (Justfile)

```just
export SOPS_AGE_KEY := `rbw get age-key-nixos | xargs`                      # password field = age SECRET key (raw)
export AGE_PUBLIC_KEY := `rbw get age-key-nixos --field=username | xargs`   # username field = age1... public key
```

So Bitwarden entry **`age-key-nixos`** is the operator's admin sops-age keypair: identity in the password field, recipient in the username field. `SOPS_AGE_KEY` (raw identity) is what sops reads; the scripts (`rotate-secrets.py`, `publish-host-keys.py`) fall back to it when `--age-key` is omitted. Per-host keys are NOT in bitwarden — they live on hosts (`sops.age.keyFile`) or are derived from ssh host keys.

## Caveats

- Official bitwarden.com server may flag CLI traffic as bots → needs a one-time `rbw register` with a personal API key (README).
- `rbw get` without unlock in scripts: it auto-prompts (pinentry) — fine interactively, will hang headless without a terminal.
