---
status: current (researched 2026-10-17)
source: https://github.com/NixOS/nixpkgs/blob/nixos-unstable/nixos/modules/services/web-apps/immich.nix + https://wiki.nixos.org/wiki/Immich
topic: services.immich option shape, ML service, postgres vectorchord, redis socket, secrets rules
---

# Source: nixpkgs immich module (nixos-unstable)

Fetched 2026-10-17 from `nixos/modules/services/web-apps/immich.nix` (498 lines, maintainer jvanbruegge). The module source carries **no "alpha" flag anymore** — earlier nixpkgs iterations described services.immich as alpha; the current unstable source exposes a hardened, complete option set (that statement is about the current source text; treat the option list below as authority rather than any older "alpha" note).

## Options

- `enable`, `package = pkgs.immich` (mkPackageOption), `user`/`group = immich`.
- `host` (default `localhost`; `""` and `"::"` listen on all interfaces — repo uses `"::"`), `port` default **2283**, `openFirewall` (default false; repo opens 2283 manually instead, on both main firewall and nebula iface).
- `mediaLocation` default `/var/lib/immich` (repo: `/mnt/nas/immich` rclone mount; must be writable by the immich user).
- `environment` — freeform str attrs (server/api/microservices env vars).
- `secretsFile` — optional env file for secrets. **Assertion: required when the database is not on a unix socket** (because then DB_USERNAME/DB_PASSWORD would be in clear env). `secretsFile` marked deprecated-superseded by putting `_secret` keys directly into `settings`.
- `settings` — JSON config rendered to `/run/immich/config.json` with every `_secret` attr swapped via `LoadCredential` (utils.genJqSecretsReplacement); `null` (default) lets admins configure Immich in the web UI instead.
- `machine-learning.enable` — **default true**; runs `immich-machine-learning` unit (port 3003, `MACHINE_LEARNING_WORKERS=1`, cache `/var/cache/immich`). Repo additionally installs `pkgs.immich-machine-learning` as a systemPackage.
- `accelerationDevices` — null = all devices accessible, `[]` = none (PrivateDevices), list = explicit `/dev/dri/renderD128` etc. Repo sets **null**. `video`/`render` groups must be added manually (repo does this) for VA-API access; see NixOS wiki Accelerated_Video_Playback via wiki.nixos.org/wiki/Immich.
- `database` — `enable` (default true → enables services.postgresql), `createDB` (default true; ensureDBOwnership), unix-socket default `/run/postgresql`, `name/user = immich`; `package` defaults to services.postgresql.package. Postgres settings: `shared_preload_libraries = ["vchord.so"]`, `search_path`; extensions pgvector+**vectorchord** (pgvecto.rs alternatives removed); `postgresql-setup` runs unaccent/uuid/cube/earthdistance/pg_trgm/vector/vchord + auto-REINDEX of `face_index`/`clip_index` when vectorchord updates.
- `redis` — `enable` default true, dedicated `services.redis.servers.immich` on a **unix socket** by default; immich-server gets SupplementaryGroups on the redis socket group.

## Units & hardening

`immich-server`, `immich-machine-learning` in a dedicated `system-immich` slice; LoadCredential-based config; world-readable-media fix via tmpfiles mode 0700 on mediaLocation.

## Repo deltas worth noting (modules/immich.nix)

- No `secretsFile` set (works because DB defaults to the unix socket — the assertion only bites without it). A commented-out `config.vaultix.secrets.immich.path` hints at a planned migration to vaultix.
- `systemd.services."immich-server.service".after = [ "mnt-nas-immich.mount" ]` — media is on an rclone SFTP NFS-style mount (`sftp-path-override=/volume1/borgbackup/immich`), so the mount dependency matters.
