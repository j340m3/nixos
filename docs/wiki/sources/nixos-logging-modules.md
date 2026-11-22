# Source: local repo + pinned nixpkgs — logging service modules

- URLs (local):
  - `modules/services/loghost.nix`
  - `modules/services/log-watchdog.nix`
  - `flake.lock`
- Local nixpkgs pin: root `nixpkgs` rev
  `ac6b2166e7a9375683b8e98f860f273222337b16`;
  `nixpkgs_3`/`nixpkgs_8` rev `55bfb4d7437bd4e09ab7cba58a43bd68eb310044`
  (2026-10-14); `nixpkgs-master` rev `5943ea99c45e75cc58eab4934846256c783ffeb8`.
- Captured: 2026-11-04
- Type: repo code + module sources at the pinned revision

## Key extracts

- `modules/services/loghost.nix`: rsyslog receiver (`imtcp`/`imudp`),
  `imjournal`, dynafile output `/persist/rsyslog/<host>/<program>.log`, plus
  `messages.log`; weekly `logrotate` to the NAS with `rotate=8` and
  compression. woody is the only durable copy; senders are journald volatile.
- `modules/services/log-watchdog.nix`: watches `/persist/rsyslog`, 48 h
  silence threshold, Telegram via sops; expected-off hosts lenny/rex/slinky/
  buzz; `sid`/`zurg` coverage is a TODO.
- Modules present at the pinned nixpkgs rev:
  `services.rsyslogd`, `services.vector`, `services.loki`, `services.alloy`,
  `services.grafana`, `services.prometheus`,
  `services.grafana-image-renderer`, `services.clickhouse`, `services.mongodb`,
  `services.graylog`, `services.victorialogs`.
- `services.graylog` defaults to `pkgs.graylog-6_0` and exposes
  `elasticsearchHosts` / MongoDB URI; it has **no OpenSearch-specific wiring**.
  Graylog 6.1.8 is not the module default, so a package override/pin is
  required.
- `services.loki` is a declarative wrapper over `services.loki.configuration`
  with `dataDir` default `/var/lib/loki`; `services.alloy` exists as a
  separate module.
- No `services.openobserve` module at the pin; OpenObserve would be a
  container/systemd unit or a packaging exercise.

## Relevance

NixOS integration is not the differentiator: Loki/Alloy/Grafana/Vector/
ClickHouse/Graylog all have modules. The real costs are RAM, disk, Java
heaps, retention correctness and report generation.

## Caveats

- Module options and default packages change with the nixpkgs pin; re-read
  the module at the revision actually deployed.
- `services.graylog` targeting Elasticsearch/OpenSearch does not validate the
  version matrix — a module that evaluates can still be an unsupported
  combination.
