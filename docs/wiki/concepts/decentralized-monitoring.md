# Concept: Decentralized (neglect-tolerant) monitoring — absence detection in-fleet

`status: current (researched 2026-10-18)`
sources: `nixpkgs-gatus-module`, `nixpkgs-uptime-kuma-module`,
`nixpkgs-netdata-module`, `nixpkgs-alertmanager-module`,
`nixpkgs-healthchecks-module`, `nixpkgs-victoriametrics-modules`, `beszel`,
`nebula-observability`; worked into the fleet reality of
`syntheses/hardness-and-resilience.md` + `concepts/observability-stack.md`
(the Zabbix poc is dead; nothing detects a host going offline — buzz VPS
died with zero alerts).

## The missing primitive: noticing silence

Everything currently deployed only fires when a *live* host notices its own
problem (notify-telegram@ on failed units, upgradeHealth, borg onFailure) or
when a human looks at grafana. A host that dies (power, repo-boot gone, NIC
dead, whole machine) sends nothing and nothing asks it anything. Every
solution below reduces to one of two mechanics:

1. **Pull absence** ("poller notices `ping` fails / exporter stops
   answering"): the *observer* must be alive; instances must watch each
   other; alerts for the observer's own death come from its peer.
2. **Push absence** ("such-a-host was supposed to ping every N min and
   didn't"): the dead host needs no cooperation, the *store* (healthchecks
   / gatus external-endpoints) must be alive; same rule — the store needs a
   watcher too.

**Any N-node decentralized design still needs ≥2 independent observers to
reach the "survives one node dying" bar** (if woody dies, mrpotatohead or a
VPS must still be able to notice and phone Telegram). Cross-checking is what
kills the "monitor died too" silent failure.

## Candidate families

### A. Config-as-code status checkers (Gatus / Uptime Kuma)

- Model: each instance polls a list of endpoints (TCP/HTTP/**ICMP**) and
  notifies Telegram on failure-threshold breaches.
- **Decentralized pattern**: put a small gatus/uptime-kuma on ≥2 hosts,
  each watching ALL other hosts' mesh IPs; both use the same sops bot
  token + group id. Overlap dedup is at the (human) Telegram level: two
  pings for one dead host is a feature (quorum-shaped), not a bug, at
  this fleet size.
- Gatus specifics (source-verified in `nixpkgs-gatus-module`):
  `services.gatus` + freeform `settings` YAML with
  `endpoints[]` (url `icmp://10.0.0.5` etc.), `alerting.telegram`
  (token/id via `environmentFile` → sops), `storage.type=sqlite`,
  `failure-threshold`,   `success-threshold`, `send-on-resolved`, plus
  `external-endpoints[].heartbeat.interval` if you want push-mode on
  specific jobs; ICMP needs CAP_NET_RAW (module grants).
- Uptime Kuma (source-verified in `nixpkgs-uptime-kuma-module`): similar
  but UI-configured (monitors/notifications live in its sqlite, not in
  git) and heavier Node.js runtime; per-tool Telegram config, bot token
  lives in the DB — worse for "config is code" habits of this repo.

### B. Metrics-stack route (prometheus/alertmanager, the substantial option)

- node_exporter everywhere (`services.prometheus.exporters.node`),
  prometheus on woody **and a second prometheus on another host** (or one
  prometheus + gatus watching the prometheus node), absence rule:
  `up{job="fleet"} == 0 for 10m` → alertmanager.
- Alertmanager HA gossip exists as a native option on NixOS: 
  `services.prometheus.alertmanager.clusterPeers` (module emits
  `--cluster.peer peer:9094`) — **firewall for 9094 TCP+UDP is NOT opened
  by the module** (`nixpkgs-alertmanager-module`).
- Telegram receiver: `telegram_configs` in the alertmanager `configuration`
  attr (bot token via `environmentFile`), or the `alertmanager-ntfy`
  module; NOT the repo's notify-telegram@.
- Watch-the-watcher hooks: include `up{instance=woody} == 0` from the
  second prometheus (and vice versa), so each prometheus owns a *different
  range of hosts* AND the other prometheus in its own scrape list.
- Cost: bigger state (TSDB, rules, retention), more moving parts; but woody
  already runs prometheus+grafana, so partially a "wire it up" job.

### C. Push store à la healthchecks (baseline; deadman's switch)

- Self-hosted healthchecks on ≥2 hosts (e.g. woody + mrpotatohead);
  each host's own `notify@`-style timer curls a
  `http://<hc-help-addr>/ping/<uuid>` for *itself* (its liveness); the two
  instances cross-watch each other via each other's ping URLs; the cron
  daemon (`sendalerts`) alerts on missing pings.
- Native absence model, grace time built in, systemd-timer + curl only = 
  zero footprint on the checked host (curl, no daemon).
- NixOS module is real (web-apps/healthchecks.nix, gunicorn + sendalerts
  units).
- Telegram via webhook-requires-public-https friction; alternately use the
  **Shell Commands** integration (enable `SHELL_ENABLED=True`, shell
  cmd does the same curl-telegram the repo already does) — keeps the
  sops secret flow local (verified feature, README).

### D. Agent-hub (beszel; lighter than everything above on agents)

- `services.beszel.agent` on every host (tiny Go daemon, openFirewall
  scoped to mesh), one hub (woody) + optionally a second hub; hub polls
  over SSH and alerts "no data"/network-monitor `NetworkMonitorLoss`.
- Alerting to Telegram via shoutrrr URL in hub UI/DB (source-verified in
  `beszel` page), so per-tool channel config again.
- Does not readily give "survives hub death" without a second hub; agents
  are pull-polled from the hub so their own silence *does* get noticed.

### E. Netdata parent-child

- `services.netdata` on every host (heavy) + streaming to 1–2 parents
  (`stream.conf` by hand through configDir — no module option), parents run
  health checks → Telegram. Big machinery on 1.8GB jessie, per-tool channel
  config (health_alarm_notify.conf), hosted cloud option explicitly
  rejected. Documented as surveyed; **not recommended** for this fleet.

### F. VictoriaMetrics

- Same rule-shape as prometheus path with vmalert; changes storage
  efficiency, not the watcher problem; cluster version has **no nixpkgs
  module**. Marginal win here since woody's prometheus is a working node
  already — skip unless storage becomes a problem.

### G. Roll-your-own over mesh (repo-idiomatic primitives)

Real, source-verified building blocks (see `nebula-observability`):

- **Ping fan-out timers**: a systemd timer on each host pings all other
  mesh IPs (inbound ICMP is allowed on the fleet already); 2 consecutive
  miss rounds → fire telegram. Each host is an independent observer of the
  others — **no role left to die**; a wrong-host mesh situation is caught
  because identity is cert-based. Cost: ~0 RAM; ~30 lines of bash per host.
- **Lighthouse-backed `query-lighthouse`/`list-hostmap`**: enable nebula
  `sshd` on a lighthouse (settings freeform supports it), then any host
  script can `ssh <lighthouse> list-hostmap -json` / 
  `query-lighthouse <ip>` and see per-peer tunnel health **fitted with the
  peer's cert fingerprint** (catches the duplicate-cert issue class from
  `syntheses/mesh-identity-conflicts.md` as a bonus).
- **nebula /metrics** (`stats.type=prometheus` in the same freeform
  settings): aggregate handshake counters + `certificate.ttl_seconds` — 
  useful grafana dashboards, NOT per-host absence (no per-peer labels,
  source-verified).
- Trap: pam.verify vs sshd gotchas — nothing blocked here but a nebula sshd
  on a public lighthouse must be bound to the mesh IP, not 0.0.0.0.

## Absence-alert window sizing (the "6 months" brief)

- Choose windows > flaky-neighbor noise: mesh-only checks have 10ms RTT and
  no provider care; VPS provider reboots and outages are the *only* natural
  flake source plus provider-instigated kernel updates. Example used in the
  synthesis: check every 5 min, alert after 2 consecutive misses + 
  `failure-threshold=3` across ≥1 observer + one-hour reopen grace between
  repeating alerts (`send-on-resolved`, then re-alert after escalation).
- Gatus: `failure-threshold ≥ 3` with 60s interval = ~3min to first alert,
  1 short false-positive-free check window.
- healthchecks: Period = timer cadence, Grace = 2–3× jitter (VPS boot
  storms), autoHeal on first ping post-recovery.
- Anti-flap for direct alerts: repeat notification only every N hours 
  (state file on disk pattern, like upgradeHealth's rolled-back-from guard
  file).

## Wiring secrets: notify-telegram@ vs per-tool notification

- `notify-telegram@` (`modules/common/update.nix:138`) is an *onFailure-
  trigger* template unit keyed by the **failed unit's name**; tools like
  gatus/uptime-kuma/healthchecks can't feed it (they aren't failing units),
  so those tools own their telegram config — sops-expose
  `telegram/bot_token`/`telegram/group_id` via `environmentFile` (gatus),
  `settings.*` (healthchecks), or a shared env file.
- Roll-your-own (G-route) messages can literally reuse the same sops
  secrets inline (the notify-telegram@ script pattern is 12 lines, it 
  directly fills Gatus's gap of "no alert sending logic in bash scripts that
  isn't already in fleet" — copy the curl block).

## Traps & gotchas (consolidated)

- alertmanager gossip port 9094 unopened by the module — cluster silently
  runs fragmented, re-alerting duplicates (each peer thinks it is alone).
- healthchecks Telegram needs *inbound* webhook/HTTPS — reject or use
  Shell Commands/Apprise instead.
- Gatus `checkConfig`-style background checks run inside the app with an
  internal semaphore (concurrency default 3): slow/unresponsive endpoints
  delay the fleet checks when many — keep dashboards to ping-heavy short
  checks for the fleet (TCP probe on 42069 SSH ports is `connect-only`).
- Any sqlite-based tool (uptime-kuma, gatus, beszel hub, healthchecks):
  keep the state on persistent storage only (jessie uses /nix/persist —
  uptime-kuma numbers match StateDirectory there), else the instance
  re-burns its alert history at each reboot.
- Round-your-own duplication: two alert senders to one group are fine; ten
  are telegram-spam risk; pair observers, don't observe from all hosts.
