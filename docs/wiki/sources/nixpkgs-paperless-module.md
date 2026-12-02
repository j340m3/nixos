---
status: current (researched 2026-10-17)
source: https://wiki.nixos.org/wiki/Paperless-ngx + https://mynixos.com/nixpkgs/options/services.paperless
topic: services.paperless option set, OCR/tika/redis, tesseract recompile for languages
---

# Source: nixpkgs paperless-ngx module (module source + wiki + option index)

Module path `nixos/modules/services/web-apps/paperless-ngx.nix`; wiki page edited 2026-09-21 shows latest paperless-ngx release **2.20.6**.

## Option set (per MyNixOS listing of services.paperless, 20 entries)

- `enable`, `package` (paperless-ngx), `user`/`group`.
- `passwordFile` — superuser password file; default admin username `admin`; create additional users with `paperless-manage createsuperuser`.
- `address` / `port` — default port **28981** (`localhost:28981`). Repo binds `address = "0.0.0.0"` port 28981 (kept LAN/mesh-reachable, no reverse proxy on woody).
- `dataDir` (module state incl. index), `mediaDir` (originals/thumbnails), `consumptionDir` + `consumptionDirIsPublic`. Repo sets only `dataDir = /mnt/nas/paperless` (rclone mount; mediaDir default stays inside).
- `database` (sqlite default; `database.createLocally = true` switches to local postgres — **repo uses this**, so paperless runs on PostgreSQL with a socket connection).
- `configureTika = true` — deploys **Apache Tika (+Gotenberg)** side units for office/e-mail parsing; repo enables it.
- `settings` — freeform `PAPERLESS_*` env map merged into the service (e.g. `PAPERLESS_OCR_LANGUAGE = "deu+eng"`, `PAPERLESS_TASK_WORKERS`, `PAPERLESS_THREADS_PER_WORKER`, `PAPERLESS_URL`).
- `environmentFile` — systemd EnvironmentFile for secrets.
- `configureNginx` — built-in reverse proxy option (glm note: the repo does **not** use it, no nginx on woody for paperless; access is direct port over LAN/nebula).
- `exporter` option set; `openMPThreadingWorkaround` (document-classifier timeout workaround).

## OCR fact (official wiki FAQ)

Setting `PAPERLESS_OCR_LANGUAGE` compiles paperless-ngx **and tesseract from source for the requested language set** — wiki FAQ «Why is Paperless being rebuilt from source…». On small VPSes this is a cache-miss trap; on airy hosts fine.

## Version-pinning policy

No manual pinning: `services.paperless.package` defaults to nixpkgs' current paperless-ngx, which tracks upstream releases (2.x); NixOS module follows upstream settings naming (`PAPERLESS_*` keys in `settings`), see nixpkgs-module source + wiki.
