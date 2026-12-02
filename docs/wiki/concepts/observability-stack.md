# Observability stack — what actually scrapes what

`status: current (researched 2026-10-17)`

Consumer/conflict-file: `sources/nixpkgs-prometheus-module.md`,
`sources/pdreker-fritz-exporter.md`, `sources/nixpkgs-grafana-module.md`,
`sources/journald-remote-and-rsyslog-forwarding.md`.

## Who runs what (verified from imports)

- **woody only** (`hosts/graphical/woody/default.nix:45-47`) imports
  `modules/prometheus.nix`, `modules/grafana.nix`, `modules/fritz-exporter.nix`.
  No other host enables any prometheus/grafana option (repo-wide grep;
  `#services.prometheus.enable = true;` commented in pricklepants).
- **woody also runs a live Zabbix stack** — `services.zabbixWeb` (zabbix74,
  frontend nginx, listen `0.0.0.0:80`) and `services.zabbixAgent` (server
  localhost) at `woody/default.nix:506-535`. `#zabbix.nix` module imports are
  commented out on woody/rex/lenny/slinky/jessie/buzz/pricklepants and the
  module file no longer exists in `modules/` — but Zabbix itself was **not**
  retired on woody; rex keeps only the `zabbix.agent` package installed plus a
  commented-out blocks with `services.zabbixServer/zabbixWeb/zabbixAgent`
  (`rex/default.nix:236, 282-299`).
- **No alertmanager anywhere** (`alertmanager` grep: zero hits; no
  `services.prometheus.alertmanagers`, no `rules`/`ruleFiles`). Prometheus ships
  with no alerting path. Alerting lives in `notify-telegram@` telegram — see
  `syntheses/hardness-and-resilience.md`. DECISION 2026-10-18: this stays —
  telegram-only alerting accepted (covers the incident classes that have
  actually bitten); revisit when trend-blindness bites. Design space for a
  later upgrade: `concepts/decentralized-monitoring.md`,
  `syntheses/neglect-detection-options.md`.
- **No cross-host metric scraping**: both scrape jobs target
  `127.0.0.1` (`modules/prometheus.nix` — job "woody" → node exporter :9000,
  job "fritz" → fritz exporter :9787). The mesh is not scraped: no
  `static_configs` referencing `constants.host.*.ip`, and prometheus :9001 is
  not listed in any `networking.firewall` allowlist.

## Scraping topology

```
                    ┌─ node_exporter :9000 (woody, defaults)
fritz.box + ─ TR-064 ┐│
fritz-rep1 + ────────┼─ prometheus-fritz-exporter :9787 (3 devices,
kueche      ─ TR-064 ┘  settings.devices via sops secrets)
                        │ scrape 127.0.0.1 (woody job 10s-default, fritz 120s/120s)
                        ▼
              prometheus :9001 ── no exporters on other hosts, nothing scrapes
                        ▼            prometheus itself remotely
              grafana :2342 ← nginx vhost grafana.kauderwels.ch (proxyPass,
                              proxyWebsockets) + firewall hole on nebula.mesh
```

- Grafana config (`modules/grafana.nix`): `settings.server.{domain="grafana.kauderwels.ch", http_port=2342}`,
  legacy-style `addr = "0.0.0.0"` (mapped via renamed option to
  `settings.server.http_addr` — note NixOS module default is 127.0.0.1, this
  bypasses it so nginx on the same host reaches it), nginx vhost with
  `proxyWebsockets = true`, TCP 2342 allowed on `nebula.mesh` (both
  `networking.firewall` and a nebula `inbound` rule for `constants.nebula.cidr`).
- **Dashboards are not declaratively provisioned**: no
  `services.grafana.provision.*` and no declarative `admin_password`/datasource
  in the repo — dashboards/datasources are hand-made in the UI; grafana state is
  its sqlite at `/var/lib/grafana` (un-provisioned ⇒ re-BY-hand after loss).
  `settings.security.secret_key` is still Grafana's public example key
  (`SW2YcwTIb9zpOOhoPsMm`) with a code comment "move it to a sops secret".
- **Retention / disk footprint**: repo sets neither `retentionTime` nor a size
  cap ⇒ module emits no flag, upstream default applies (720d on current
  prometheus builds; the NixOS module exposes `retentionTime` but **no**
  `retentionSize` — cap with `extraFlags = ["--storage.tsdb.retention.size=…"]`).
  TSDB lives in `/var/lib/prometheus2/` (StateDirectory).
- woody's own logs are nowhere in the mesh-wide path because woody is the
  *destination* — see loghost section.

## fritz-exporter specifics

- `fritz` exporter option (nixpkgs): `settings.devices` list with
  `name`/`hostname`/`username`/`password_file`/`host_info`; passwords via
  `sops.secrets."prometheus/fritz/{router,fritz-rep1,kueche}"` owned by
  `fritz-exporter` user, `restartUnits = [ "prometheus-fritz-exporter.service" ]`.
- Router has `host_info = true` (heavily increases scrape time — readthedocs
  says budget ~30s per host with host_info); repo answers with
  `scrape_interval = 120s; scrape_timeout = 120s` ("2× 30s since i have 2 hosts
  that need 30s" — the two repeaters). Upstream default port 9787.
- Metric coverage: base/software/LAN/WAN/DSL/fibre/PPP/WiFi/telephony/DOCSIS +
  Home Automation metrics; dashboards 13983 (no host_info needed) / 17751
  (requires host_info) — repo dashboards are UI-made, these IDs are the natural
  import path.
- Fritz!OS password limit 32 chars ⇒ sops-provided device passwords must be
  chosen so they match what the box accepted.

## Loghost: who collects whose logs

Mechanism (verified from `modules/logging.nix` + `modules/loghost.nix`) is
**rsyslog omfwd over TCP, not systemd-journal-remote**:

1. Every host that imports `modules/logging.nix` (lenny, rex, slinky, jessie,
   buzz, mrpotatohead, pricklepants — woody does not, it is the server) runs
   journald with `Storage = "volatile"`, `RuntimeMaxUse = "64M"`,
   `ForwardToSyslog = false` (RAM-only journal; stale persistent journals are
   wiped each boot via tmpfiles `R /var/log/journal`). NixOS-module-global
   journal cap (`modules/common/update.nix`): `SystemMaxUse = 200M` default.
2. rsyslog reads the journal (imjournal, state-file + rate-limit 30000/300s),
   mirrors a few files to `/var/log/{auth.log,syslog,...}` (hourly logrotate,
   rotate 0, copytruncate at 100K) **and forwards everything** to
   `constants.host.woody.ip` (10.0.0.3) : 514 **TCP** with
   `action.resumeRetryCount="-1"` and a disk-assisted queue
   (`queue.filename="qfwd"`, `maxDiskSpace="32m"`, `saveOnShutdown="on"`) — a
   32MB offline buffer per client before/during a woody outage.
3. woody's `services.rsyslogd` listens imtcp **and** imudp :514 (UDP allowed for
   "legacy clients until rebuilt; drop after migration") and writes
   `/persist/rsyslog/%HOSTNAME%/{%PROGRAMNAME%.log,messages.log}`.
   woody's own journal keeps only `MaxRetentionSec = "1week"`.
4. Rotation offload: `services.logrotate` moves old logs to
   `/mnt/nas/rsyslog` — an rclone **rclone:SFTP** mount
   (`rsyslog:rsyslog` → `bergmannnas.fritz.box`, borg user, Synology at
   `/volume1/borgbackup/rsyslog`; heavily rate-limited `tpslimit=8`,
   `bwlimit=1K`, `vfs-write-back=1m`, automount with `network-online` gating) —
   the long-term log archive lives on the NAS, not on woody.
- Upstream alternative documented for the record: `services.journald.remote` +
  `services.journald.upload` (TLS, port 19532, per-host `.journal` files) exists
  in NixOS and replaces both the imjournal reading and the syslog-514 grammar —
  this fleet picked rsyslog instead; the modules' `ForwardToSyslog=false`
  comments show the duplicate-entry trap they designed around.
- No metric-based scraping of the log files: fail2ban/metrics from syslog are
  not wired; the only log-derived alerting is the journal-agent telegram on
  failed units.
