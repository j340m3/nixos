# Source: Prometheus Alertmanager — nixpkgs module (HA clustering verified)

`status: current (researched 2026-10-18)`

- Module: `nixos/modules/services/monitoring/prometheus/alertmanager.nix`
  (raw.githubusercontent.com/NixOS/nixpkgs/nixos-unstable/...) — read in full.
- Related already-vaulted page: `sources/nixpkgs-prometheus-module.md`
  (server options, `alertmanagers` list default-empty, exporters framework).
- Consumers: `concepts/decentralized-monitoring.md`,
  `syntheses/neglect-detection-options.md`.

## Options (from source)

`services.prometheus.alertmanager`: `enable`, `package`
(`pkgs.prometheus-alertmanager`), `configuration` (attrs, envsubst'd) or
`configText`, `checkConfig` (default true → `amtool check-config`, **secret
file refs fail amtool inside sandbox** — flip off or use environment vars),
`logLevel/Format`, `webExternalUrl`, `listenAddress` (default "" = all), 
`port` (9093), `openFirewall` (bool/false, opens only 9093),
`clusterPeers` (listOf str), `extraFlags`, `environmentFile`.

## HA / watcher-survival wiring (the reason this page exists)

- `clusterPeers` is rendered to **`--cluster.peer <peer>:9094`** per peer —
  that's alertmanager's gossip-cluster mode (N/2-up quorum, dedup of
  notifications across replicas). So `clusterPeers = ["10.0.0.3" "10.0.0.6"]`
  gives the two-node alerting quorum natively.
- **Trap**: the module only opens `cfg.port` (9093) in the firewall.
  Clustering additionally needs **TCP 9094 and UDP 9094 reachable between
  cluster peers** — must be added by hand (`networking.firewall` + nebula
  inbound if clustered over the mesh). Nothing in the module does it.
- Alertmanager has **no mute/notification-merge for "both of us see this"
  built into the Nix config surface** — dedup happens in the cluster itself,
  so two instances firing the same alert to one Telegram receiver is solved
  by the gossip dedup, not by config.
- `configuration` supports the standard receiver set:
  `webhook`, `telegram_configs` (native receiver: bot_token/chat_id incl.
  parse_mode), email, etc. Telegram receiver values can come from
  `environmentFile` (`$BOT_TOKEN` interpolation — module runs envsubst).

## Prometheus-side absence detection (canonical form)

- `services.prometheus.scrapeConfigs` targeting every host's node_exporter
  + `services.prometheus.rules` (module option, appended into
  prometheus.yml) with `up == 0 for Nm` → fires into `alertmanagers`
  (`services.prometheus.alertmanagers = [ labels web ]` — default empty ⇒
  no alerting path; see `sources/nixpkgs-prometheus-module.md`).
- Exporters: node_exporter service option
  `services.prometheus.exporters.node.{enable,port,openFirewall}` verified
  in the same source page; systemd/systemd-unit exporter exists as well.

## Watch-the-watcher notes

- Watchdog pattern (prometheus source): a constant-firing alert
  (`expr: vector(1)`) routed to a push-destination; if the *absence* of the
  watchdog arrives elsewhere, the watcher is dead. In-fleet equivalent:
  a gatus/healthchecks instance watching the prometheus/alertmanager
  instances (their own dashboards/ping endpoints fall silent on death), or
  the operator's one-in-a-long-time manual catch-up.
- Alertmanager cluster itself: if **both** members die, deaths are mutually
  consistent (goes quiet) — watchdog of the last resort remains the operator
  phone (Telegram sends nothing). Any 2-node design has this residual window.
