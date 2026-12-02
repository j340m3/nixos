# Source: Self-hosted healthchecks (cron-monitoring, push model) — nixpkgs module + README

`status: current (researched 2026-10-18)`

- Module: `nixos/modules/services/web-apps/healthchecks.nix`
  (raw.githubusercontent.com/NixOS/nixpkgs/nixos-unstable/...) — read in full.
- README: github.com/healthchecks/healthchecks (master) — fetched.
- Consumers: `concepts/decentralized-monitoring.md`,
  `syntheses/neglect-detection-options.md`.

## What healthchecks is (README, verified)

- Cron job monitoring: **the monitored thing must POST to the instance**
  (`/ping/<uuid>` over HTTP(S), or email). A check has `Period` +
  `Grace Time`; no ping in time → alert ("dead-man's switch" push model —
  the *absence* of a ping is the signal; the dead host never needs to run).
- Building blocks: Python/Django + PostgreSQL/MySQL/MariaDB (hosted building
  blocks; the module default below is sqlite), `sendalerts` continuous poller
  + web + `sendreports` are separate always-running processes.
- Integrations 25+, incl. **Telegram — with a catch (both README-verified
  and config-visible)**: requires `TELEGRAM_TOKEN`,
  `manage.py settelegramwebhook` → **Telegram must be able to call our site's
  webhook; `SITE_ROOT` must be public https**. In-fleet this is a real
  friction point versus gatus/uptime-kuma which only *call out*.

## NixOS module (source-verified)

`services.healthchecks`: `enable` ("expected behind reverse proxy"),
`package`, `user`/`group`, `listenAddress`(localhost)/`port` (8000),
`dataDir` (/var/lib/healthchecks), `settingsFile`, `settings` (freeform
env-attrs; typed: `ALLOWED_HOSTS` (default "*"), `SECRET_KEY_FILE`,
`DEBUG=false`, `REGISTRATION_OPEN=false`, `DB` enum sqlite/postgres/mysql
with sqlite default `dataDir/healthchecks.sqlite`).

Units created: `healthchecks.target` + `healthchecks-migration`,
`healthchecks` (manage.py compress/collectstatic + **gunicorn**),
`healthchecks-sendalerts`, `healthchecks-sendreports` (all user
healthchecks, EnvironmentFile from settings). `healthchecks-manage`
wrapper installed for `createsuperuser`/`telemetry`-style CLI work.

## Fit notes for this fleet

- Absence detection baseline: every service + a `systemd.timer` on each host
  curls its own `/ping/uuid` every N minutes; the instance's `sendalerts`
  does the "did it stop arriving" logic, including **grace time** built in.
- SPOF: a single instance is exactly the single-node watcher problem; need
  ≥2 instances each watching the other's ping URL (reciprocal deadman) to
  be neglect-tolerant.
- Cost: Django+gunicorn+2 workers ≈ 100–200MB RAM; SQLite fine at fleet scale.
- Secrets: bot token / chat id go into `settings.*` env (sops environmentFile
  or settingsFile) — settingsFile has priority over settings.
