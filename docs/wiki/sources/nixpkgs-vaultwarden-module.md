---
status: current (researched 2026-10-17)
source: https://github.com/nixos/nixpkgs/blob/master/nixos/modules/services/security/vaultwarden/default.nix
topic: services.vaultwarden option shape, env-file generation, sqlite backup timer, nginx integration
---

# Source: nixpkgs vaultwarden module (master / unstable)

Fetched 2026-10-17 from `nixos/modules/services/security/vaultwarden/default.nix` (not web-apps — it lives under `security/`).

## Option shape

- `services.vaultwarden.enable`; `dbBackend = "sqlite" | "mysql" | "postgresql"` (default sqlite).
- `config` — attrs of `nullOr (bool|int|str)` that are written to a generated `vaultwarden.env` fed to the service as `EnvironmentFile`. Keys are env-var names; camelCase (e.g. `disable2FARemember`) is auto-converted to UPPER_SNAKE. Supported keys = vaultwarden's own `.env.template` for the packaged version (repo verified 1.37.3 exposes `SIGNUPS_ALLOWED`/`INVITATIONS_ALLOWED` but **no `DISABLE_USER_REGISTRATION`** — see modules/vaultwarden.nix comment block).
- Defaults in the NixOS module: `ROCKET_ADDRESS = "::1"`, `ROCKET_PORT = 8222`; `DATA_FOLDER` is always set to the state dir. `StateDirectory`: `bitwarden_rs` for `stateVersion < 24.11`, else `vaultwarden` (dataDir `/var/lib/vaultwarden`).
- `environmentFile` — extra env file(s) (coerced list) for secrets **not** in the Nix store (`ADMIN_TOKEN`, `SMTP_PASSWORD`). The Nix-module `config` set itself is rendered with `pkgs.writeText` into the store — anything placed in `config` is world-readable, so secrets must go through `environmentFile`.
- `backupDir` — creates `backup-vaultwarden.service` (oneshot `backup.sh`, sqlite `.INCLUDE` dump via the `sqlite` package) + timer default `23:00`, runs **before** vaultwarden.service; **assertion: backupDir only works with sqlite**.
- `configureNginx = true` — opinionated nginx vhost on `domain` (`forceSSL`, websockets hub endpoints) + `services.nginx.upstreams`; requires `domain`.
- `configurePostgres = true` — local postgres user/db, sets `DATABASE_URL = postgresql:///vaultwarden?host=/run/postgresql`.
- `package` (`pkgs.vaultwarden`, bare-metal rust service with heavy systemd hardening), `webVaultPackage` (bundled admin web vault).

## Facts the repo's comments rely on (now verified in source)

- `SIGNUPS_ALLOWED` / `INVITATIONS_ALLOWED` are plain env keys in `config` — confirmed they flow into the generated env file; vaultwarden 1.37.3 computes `disableUserRegistration = (!signups_allowed && whitelist empty && (mail_enabled || !invitations_allowed)) || sso_only`, matching the reasoning in `modules/vaultwarden.nix:24-45`.
- Service hardening: `ProtectSystem=strict`, `StateDirectoryMode=0700`, ` LimitNOFILE=1048576`, `Restart=always`.

Repo (`modules/vaultwarden.nix`) uses the module's own options (`enable`, `config` incl. `ROCKET_ADDRESS = "127.0.0.1"` overriding the `::1` default, `backupDir`) and hand-rolls its nginx vhost with `enableACME` instead of `configureNginx`.
