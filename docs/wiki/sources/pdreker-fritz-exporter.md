# Source: fritz-exporter (pdreker/fritz_exporter) docs + nixpkgs exporter option

`status: current (researched 2026-10-17)`

- NixOS option: `nixos/modules/services/monitoring/prometheus/exporters/fritz.nix` — https://raw.githubusercontent.com/NixOS/nixpkgs/master/nixos/modules/services/monitoring/prometheus/exporters/fritz.nix
- Upstream docs: https://fritz-exporter.readthedocs.io/fritzexporter-v3.5.1/ (and v2.1.2 PDF for env-var/config-file syntax)
- Package: `pkgs.fritz-exporter` (Python, TR-064 via `fritzconnection`; supports Fritz!Box **and** Fritz!Repeater, multi-device)
- Consumer: `concepts/observability-stack.md`

## NixOS module options (`services.prometheus.exporters.fritz`)

| Option | Default | Notes |
|---|---|---|
| `enable` | false | service `prometheus-fritz-exporter` |
| `port` | **9787** | also pulled into the generated YAML as `exporter_port` (internal) |
| `listen_address` | `0.0.0.0` | internal |
| `settings` | freeform YAML | `yaml.generate` config file, passed as `--config <file>`; `DynamicUser=false` |
| `settings.devices` | [] | list, each: `name`, `hostname` (default `fritz.box`), `username`, `password_file` (path), `host_info` (default false) |
| `settings.log_level` | INFO | DEBUG/INFO/WARNING/ERROR/CRITICAL |

## Upstream tool semantics

- Scope: exporter (fritz_exporter) → prometheus scrapes it → grafana; **you cannot connect grafana to the exporter directly**.
- Metric groups: base info (model/serial/uptime), software/update check, LAN stats (Ethernet), WAN stats incl. delegated IPv6 prefix, DSL, Fibre/GPON, PPP, WiFi, provider mgmt channel, telephony counts, WAN layer1 (64-bit `fritz_wan_layer1_max_bitrate_bps`; classic `fritz_wan_max_bitrate` can be wrong/stuck on multi-gig links), DOCSIS channels, Home Automation (switches, heating valves, temps, power meters) — window/door sensors not yet reported.
- `host_info = true`: two extra TR-064 calls **per known device** — extremely slow; docs say "make sure your Prometheus scrape_timeouts are set appropriately (**30s** should be OK for most setups, but you may need to go even higher)".
- Fritz!OS caps passwords at 32 chars (07.25+); longer ⇒ exporter gets `401 Unauthorized`.
- Official Grafana dashboards: ID 13983 (general), 17751 (requires host_info) — both bundled as JSON in the repo (`misc/grafana/`).
- Peer-committed module using this is **not** upstream "pawelroman"; upstream is **pdreker/fritz_exporter** (nixpkgs `pkgs.fritz-exporter`, pre-v2.1.2 mirrored from pdreker).
