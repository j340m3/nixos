# Source: Gatus (TwiN/gatus) — nixpkgs module + README

`status: current (researched 2026-10-18)`

- Module: `nixos/modules/services/monitoring/gatus.nix`
  (raw.githubusercontent.com/NixOS/nixpkgs/nixos-unstable/...) — read in full.
- README: github.com/TwiN/gatus (master), fetched; alerting/endpoints/FAQ read.
- Consumers: `concepts/decentralized-monitoring.md`,
  `syntheses/neglect-detection-options.md`.

## Module options (all of them, from source)

| Option | Type/Default | Notes |
|---|---|---|
| `services.gatus.enable` | bool/false | |
| `services.gatus.package` | `pkgs.gatus` | mkPackageOption |
| `services.gatus.configFile` | path, default `(pkgs.formats.yaml {}).generate "gatus.yaml" settings` | overrides `settings` entirely |
| `services.gatus.environmentFile` | nullOr path | loaded via systemd EnvironmentFile → env-var interpolation `${VARIABLE}` in the YAML; the sops path for the Telegram token |
| `services.gatus.settings` | freeform YAML submodule (only `web.port` pinned, default 8080) | everything else is upstream `gatus.yaml` |
| `services.gatus.openFirewall` | bool/false | opens only `settings.web.port` TCP |

Unit: `systemd.services.gatus`, `DynamicUser=true`, `Type=simple`,
`Restart=on-failure`, `StateDirectory=gatus` (sqlite lives at
`/var/lib/gatus/gatus.db` because upstream `storage.path` defaults into the
state dir), `AmbientCapabilities = CAP_NET_RAW` (for `icmp://` ping checks via
prometheus-community/pro-bing — no manual wrapper needed on NixOS).
No Telegram/server-specific options: alerting is pure config.

## Upstream config facts (README)

- Check types: HTTP(S), TCP, UDP, gRPC, WebSocket, DNS, mTLS/STARTTLS, SSH,
  **ICMP (`icmp://` prefix)**, domain/cert expiry. ICMP conditions limited to
  `[CONNECTED]`, `[IP]`, `[RESPONSE_TIME]`; default timeout for HTTP/TCP/ICMP
  is 10s (client config can change it).
- Telegram alerting (all params verified in README):
  `alerting.telegram.token` (required), `alerting.telegram.id` (chat id,
  required), `alerting.telegram.topic-id`, `alerting.telegram.api-url`
  (default `https://api.telegram.org`), `alerting.telegram.client`,
  `alerting.telegram.default-alert`, `alerting.telegram.overrides`.
- `default-alert` params (per provider): `enabled`, `failure-threshold`
  (needed failures in a row before firing), `success-threshold` (successes
  before resolved), `send-on-resolved`, `description`. Per-endpoint `alerts`
  override; must still name `type: telegram` on the endpoint.
- `endpoints[].interval` default 60s; `concurrency` default 3 (a semaphore —
  many slow endpoints delay checks; interval is not hard-real-time).
- Storage: `storage.type` = `memory` (default) / `sqlite` / `postgres`;
  `storage.path`; results ret capped by `maximum-number-of-results` (100).
- **Push model exists**: `external-endpoints[]` with `token` +
  `heartbeat.interval` — if no agent pushes `POST /api/v1/endpoints/{key}/external?success=…`
  within the interval, alert fires. This is a native dead-man's switch:
  absence detection without polling the dead host from outside.
- **Multi-instance visibility**: `remote.instances` (`endpoint-prefix`,
  `url`) EXPERIMENTAL — pulls `/api/v1/endpoints/statuses` from another Gatus
  for one dashboard. Not quorum/dedup of alerting; visual only.
- Metrics: `metrics: true` exposes `/metrics` (prometheus format).
- Footprint claim in README: "Low resource consumption ... negligibly small"
  (Go binary). No public RSS numbers — unverified, measure at deploy.
