# Source: services.prometheus module + exporters framework (nixpkgs master)

`status: current (researched 2026-10-17)`

- Module: `nixos/modules/services/monitoring/prometheus/default.nix` — https://raw.githubusercontent.com/NixOS/nixpkgs/master/nixos/modules/services/monitoring/prometheus/default.nix
- Exporter framework: `nixos/modules/services/monitoring/prometheus/exporters.nix` — same URL pattern
- Consumer: `concepts/observability-stack.md`

## Server options (concrete names)

| Option | Default | Notes |
|---|---|---|
| `services.prometheus.enable` | false | |
| `port` | 9090 | repo module overrides to 9001 (`modules/prometheus.nix`) |
| `listenAddress` | `"0.0.0.0"` | |
| `stateDir` | `"prometheus2"` | `/var/lib/<stateDir>/data` via systemd StateDirectory |
| `globalConfig` | attrs | `scrape_interval` default "1m" etc. |
| `scrapeConfigs` | [] | managed submodule w/ `job_name`, `scrape_interval`, `scrape_timeout`, `static_configs`, `metrics_path` ("/metrics") |
| `retentionTime` | null | ⇒ upstream prometheus default (no flag emitted; TSDB default 15d in stock config, 720d on the nixos.org example build); repo sets nothing ⇒ flag omitted |
| retention **size** | not exposed | module only emits `--storage.tsdb.retention.time`; cap disk via `extraFlags = ["--storage.tsdb.retention.size=..." ]` (upstream flag default `0B`) |
| `extraFlags`, `configText`, `checkConfig` (default true — promtool check) | | |
| `alertmanagers` | [] | list of attrs forwarded into `alerting.alertmanagers`; default means **no alerting path** |
| `rules` / `ruleFiles` | [] | appended to generated `prometheus.yml` |
| `enableReload` | false | HTTP-config reload instead of restart |

`services.prometheus.environmentFile` was **removed** in favor of native secret files (`basic_auth.password_file`, `authorization.credentials_file`). `services.prometheus2` is a renamed alias → `services.prometheus`.

## Exporter framework (`exporters.nix`)

- ~95 named exporters generated as `services.prometheus.exporters.<name>`; includes **both** `"fritz"` and `"fritzbox"`, plus `node`, `restic`, `borgmatic`, `systemd`, `fail2ban`, `smartctl`, etc.
- Per-exporter common options: `enable`, `port` (module-specific default), `listenAddress` ("0.0.0.0"), `extraFlags`, `openFirewall` (default false), `firewallFilter`/`firewallRules`, `user`/`group` (`<name>-exporter`, DynamicUser by default).
- Every exporter service gets hardened defaults: `MemoryDenyWriteExecute`, `NoNewPrivileges`, `ProtectSystem=strict`, `RestrictAddressFamilies`, `Restart=always`.
- Usage pattern the repo relies on: server scrapes `127.0.0.1:${toString config.services.prometheus.exporters.<name>.port}`.
