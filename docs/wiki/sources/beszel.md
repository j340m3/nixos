# Source: Beszel — henrygd/beszel README + nixpkgs modules

`status: current (researched 2026-10-18)`

- README: github.com/henrygd/beszel `readme.md` (branch main) — fetched.
- Modules (raw.githubusercontent.com/NixOS/nixpkgs/nixos-unstable/...):
  `nixos/modules/services/monitoring/beszel-hub.nix` + `beszel-agent.nix` —
  option names read.
- Notification path verified in source:
  `internal/alerts/notification_client.go` → **shoutrrr** router
  (`github.com/nicholas-fedor/shoutrrr`) — Telegram is a shoutrrr service
  (`telegram://token@bot_id/chat_id`); exact URL template to confirm at
  deploy time (note below).
- Network absence alert verified in source:
  `internal/alerts/alerts_network_monitors.go` defines
  **`alertNameNetworkMonitorLoss`** — agents monitor network targets and
  alert when loss/threshold is exceeded ("Network monitoring: ... directly
  from agents", README). That is a built-in absence-detection primitive.
- Consumers: `concepts/decentralized-monitoring.md`,
  `syntheses/neglect-detection-options.md`.

## Architecture (README, verified)

- **Hub**: web app on PocketBase (sqlite), dashboard, alerts, backups;
  agents connect **hub → agent over SSH** (brokered; agent port default
  45876). The hub polls agents — so an agent/its host can die silently and
  the hub notices "no data" on its own (systems dimension), **as long as the
  hub is alive**; see concepts page for the hub-watch problem.
- **Agent**: tiny Go collector on each node: CPU/mem/disk/disk-io/net/load/
  temps/fans/GPU/battery/containers (Docker/Podman)/SMART/ZFS.

## NixOS modules (option names)

- `services.beszel.hub`: `enable`, `host`, `port`, `dataDir`, `environment`,
  `environmentFile`. Unit: DynamicUser etc. (`beszel-hub serve --http=…`).
- `services.beszel.agent`: `enable`, `dataDir`, `openFirewall` (45876), 
  `smartmon.package` (SMART via smartmontools + disk group), `deviceAllow`, 
  `environment` (typed: `SKIP_SYSTEMD`, `SKIP_GPU`, `GPU_COLLECTOR`, …), 
  `environmentFile`, `extraPath`.

## Alerts

- "Alerts: Configurable alerts for most metrics. Supports many notification
  services." (via the settings UI → shoutrrr URL). Alert types include
  status/system-is-down handling by the hub itself (no data from agent).
- No per-tool systemd wiring for `notify-telegram@`; notification from hub
  → telegram via shoutrrr **bot token in the hub's DB/config** (web UI), not
  sops-managed.

## Fit notes

- Agent is the lightest of all surveyed per-host collectors (Go, single
  binary; Docker image size is a selling point). jessie-compatible RAM-wise
  (tens of MB), evidence base for this is README "lightweight" + docker
  badge, **no per-process RSS numbers verified — measure at deploy**.
- Hub = single node unless 2× hub; two hubs would each need their own
  systems/alerting (no gossip/cluster between hubs) — dedup would be
  phone-level Telegram spam unless you pair them alert-side.
- Mesh compatibility with nebula: agents talk over mesh if `openFirewall`
  is scoped to the mesh CIDR and hub targets the nebula IPs.
