---
status: current (researched 2026-10-17)
source: https://github.com/NixOS/nixpkgs/blob/nixos-unstable/nixos/modules/services/web-apps/nextcloud.nix
topic: services.nextcloud option shape in unstable (26.11-era), pinning policy, php-fpm pools, secrets via LoadCredential
---

# Source: nixpkgs nextcloud module (nixos-unstable)

Fetched 2026-10-17 from `nixos/modules/services/web-apps/nextcloud.nix` (nixos-unstable, 1784 lines). Still a **single-instance** module (`cfg = config.services.nextcloud`, one `services.phpfpm.pools.nextcloud`) — no per-instance/`mainService` consolidation has landed in unstable as of this date.

## Option shape (what the repo actually uses)

- `enable`, `hostName`, `home` (storage path, default `/var/lib/nextcloud`), `datadir` (defaults to `home`; holds `config.php` + data dir).
- `package` — **must be set explicitly**; module default derives from `system.stateVersion`: `stateVersion < 26.11 → pkgs.nextcloud33`, else `pkgs.nextcloud35`. `latest = 35` with relatedPackages nextcloud33/34/35. Upgrade is one major at a time; the module emits `upgradeWarning` per version (nextcloud34 → NixOS 26.11). `pkgs.nextcloud` bare attribute throws.
- `database.createLocally = true` → enables postgresql/mysql locally, **assertion: `cfg.config.dbpassFile == null`** (socket auth only). `config.dbtype` must be explicitly set (`pgsql|mysql|sqlite`) — defaulted-to-sqlite was removed in 25.05.
- `configureRedis = true` default. `caching.redis` loads the PHP redis extension only if set.
- `settings` — freeform JSON submodule appended to config.php (`trusted_domains`, `overwriteprotocol`, `default_phone_region`, mail_* etc.); `extraOptions` was renamed into it.
- `config.adminuser`/`adminpassFile` — set **only during initial setup** by `nextcloud-setup.service`; since Nextcloud ≥32 `adminuser = null` disables admin-creation on fresh installs.
- `secretFile` — path to a **JSON file** whose contents are `array_replace_recursive`d into config.php; read via `nix_read_secret_and_decode_json_file` from systemd `LoadCredential` (credential name `secret_file`).
- `secrets` — attrset name→file, each read into a config.php entry via `LoadCredential` (e.g. `services.nextcloud.secrets.mail_smtppassword`).
- `extraApps` (appid→package from `config.services.nextcloud.package.packages.apps`) + `extraAppsEnable`; `appstoreEnable` defaults disabled when extraApps present.
- `maxUploadSize` sets php `upload_max_filesize`/`post_max_size`/`memory_limit` and nginx client_max_body_size.
- php-fpm: `poolSettings` (pm dynamic/120 children default), `phpOptions` (additive; `opcache.interned_strings_buffer` default 8), `phpExtraExtensions`, `nginx.enableFastcgiRequestBuffering`, `nginx.hstsMaxAge`.
- nginx vhost keyed by `hostName` is created by the module itself (php-fpm + rewrite rules); HSTS on by default when `https = true`.

## Notable systemd wiring

`nextcloud-setup`, `nextcloud-cron` timer (5 min), `nextcloud-occ` wrapper (uses `systemd-run` with `LoadCredential` when used outside a unit, `sudo --user=nextcloud` otherwise). App store paths: bundled apps (`writable=false`), nix-apps linkfarm, `${home}/store-apps` writable geometric.

## Citation note

Repo usage `modules/nextcloud.nix` uses exactly `home`, `hostName`, `package = pkgs.nextcloud35`, `database.createLocally`, `configureRedis`, `maxUploadSize`, `secretFile`, `settings`, `config.dbtype/adminuser/adminpassFile`, `extraApps*` — all still valid option names on unstable.
