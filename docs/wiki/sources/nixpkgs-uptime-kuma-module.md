# Source: Uptime Kuma (louislam/uptime-kuma) — nixpkgs module + README

`status: current (researched 2026-10-18)`

- Module: `nixos/modules/services/monitoring/uptime-kuma.nix`
  (raw.githubusercontent.com/NixOS/nixpkgs/nixos-unstable/...) — read in full.
- README: github.com/louislam/uptime-kuma (master) fetched via GitHub page.
- Consumer: `concepts/decentralized-monitoring.md`.

## Module options

| Option | Default | Notes |
|---|---|---|
| `services.uptime-kuma.enable` | false | |
| `services.uptime-kuma.package` | `pkgs.uptime-kuma` | Node.js ≥ 20 server, `ExecStart=uptime-kuma-server` |
| `services.uptime-kuma.appriseSupport` | false | path += apprise |
| `services.uptime-kuma.settings` | freeform attrsOf str → env | module defaults: `DATA_DIR=/var/lib/uptime-kuma/`, `NODE_ENV=production`, `HOST=127.0.0.1`, `PORT=3001`, `UPTIME_KUMA_DB_TYPE=sqlite` |

Unit: DynamicUser, hardened (`MemoryDenyWriteExecute=false` explicitly —
enabling it breaks execution), StateDirectory uptime-kuma (mode 750).
`enable` docstring: "assumes a reverse proxy to be set". No built-in auth
proxy integration, no notification-server-side options (notifications are
configured per-monitor in the UI: Telegram is one of "90+" providers,
README-verified; bot token + chat id entered via web UI and stored in the
sqlite DB inside `/var/lib/uptime-kuma` — **not sops-managed**).

## README facts

- Monitor types: HTTP(s)/keyword/JSON-query, TCP, WS, ping, DNS record,
  **push (dead-man style), Steam, docker containers**; 20s min interval;
  multi status pages, ping chart, cert info, 2FA.
- Notification providers incl. Telegram (screenshot shows sample).
- Multi-instance: each instance is standalone (sqlite); no built-in
  federation apart from each instance notifying the same Telegram channel.
- Non-docker install wants Node ≥ 20.4 + pm2; NixOS module handles that.
- Footprint: Node.js runtime + sqlite → order of 100–250 MB RSS is commonly
  reported upstream; **no official number in README — unverified, measure**.
