# Synthesis: Neglect detection — silent-death options for THIS fleet

`status: current (researched 2026-10-18)`

Feeds: `sources/nixpkgs-gatus-module`, `sources/nixpkgs-uptime-kuma-module`,
`sources/nixpkgs-netdata-module`, `sources/nixpkgs-alertmanager-module`,
`sources/nixpkgs-healthchecks-module`, `sources/nixpkgs-victoriametrics-modules`,
`sources/beszel`, `sources/nebula-observability`; fleet reality from
`concepts/decentralized-monitoring.md`, `concepts/observability-stack.md`,
`syntheses/hardness-and-resilience.md`, `concepts/nebula-mesh.md`.

Brief: hosts must survive ~6 months without an operator noticing a dead VPS
(recent: buzz went down with zero alerts). No external SaaS. Zabbix is a
dead poc to retire. woody-centric designs with a single dead-only-if-silent
node are disallowed. Telegram (sops token+group) works fleet-wide via
`notify-telegram@` (`modules/common/update.nix:138`).

Headless hosts to protect: woody, jessie (1 core / 1.8GB RAM), mrpotatohead,
pricklepants, buzz (offline today). All mesh members (nebula 10.0.0.0/24, 
IPs in `global/constants.nix`), inbound ICMP allowed mesh-wide.

## Evaluation table

| Option | Detects absence w/o dead host | Survives N-1 death | jessie footprint | NixOS module verified | notify-telegram@ fit | One-human complexity |
|---|---|---|---|---|---|---|
| Gatus ×2 (woody + mrpotatohead) | ✅ polls ICMP/TCP | ✅ each watches all + the other | tiny Go svc (~20–60MB, unverified-measure) | ✅ `services.gatus` | own `alerting.telegram` via environmentFile | LOW — pure YAML in git |
| Uptime Kuma ×2 | ✅ | ✅ | Node.js ~100–250MB (unverified) | ✅ `services.uptime-kuma` | per-tool UI config, not code | MED — state in DB not git |
| Self-healthchecks ×2 | ✅ push-store | ✅ cross-watch pings | Django ~100–200MB ×2 | ✅ `services.healthchecks` | via Shell-commands integration | MED — more units, more processes |
| prometheus ×2 + alertmanager ×2 cluster | ✅ `up==0` rules | ✅ gossip HA (needs manual 9094) | prom+rule; woody already has one | ✅ incl. `clusterPeers` | `telegram_configs` receiver | MED-HIGH — rules+2 clusters |
| Prometheus ×2 only (no alertmanager) | ✅ `up==0` rules | ✅ | larger state | ✅ | via webhook → notify script | HIGH custom glue |
| VictoriaMetrics + vmalert | ✅ | same as prometheus shape | prom smaller; cluster needs no module | ✅ single-node only | alertmanager needed | MED |
| Netdata parent-child | ✅ | ✅ | too heavy jessie | ✅ (stream.conf by hand) | health_alarm_notify | HIGH |
| Beszel (agent everywhere, 1–2 hubs) | ✅ hub noticing no-data | hub(S) risk | tiny agent | ✅ agent+hub | shoutrrr in hub DB | LOW-MED |
| **Roll-your-own ping timers (bash+systemd)** | ✅ ICMP from peer | ✅ every host observer, no role dies | ~0 | n/a (repo pattern) | **native, reuses the sops curl block** | VERY LOW |
| Nebula-sshd + list-hostmap queries | ✅ query-lighthouse | ✅ any host queries any lighthouse | ~0 (sshd build-in) | via nebula settings freeform | same curl pattern | LOW, needs sops SSH keying |

### Note about "prometheus + alertmanager is complete"

The substantial option exists in reality: `services.prometheus.rules`
+ `services.prometheus.alertmanagers`(woody) — plus the cluster
`clusterPeers` support giving gossip HA — but rules over 5 instances, two
prometheus topologies, retention caps (`extraFlags` size trap, see
`sources/nixpkgs-prometheus-module.md`) and a Telegram receiver config sum
to a lot of surface for the same outcome as A or G for the fleet's actual
question: "did the host go dark?".

## Ranked recommendation

### #1 cheapest credible — the ping-fan-out timer (G-route taken seriously)

A shared `modules/fleet-monitor.nix` enabled on the 5 headless+woody hosts:

- systemd timer, every 300 s, per host: iterates all mesh IPs it is
  *supposed to see* (from `constants.host`), 2× miss (`ping -c1 -w2`
  twice) → `curl` the Telegram bot (the same 12-line block as
  `notify-telegram@`, same sops secrets) with "host X: silent N rounds".
- Re-alert state file (e.g. `/var/lib/fleet-monitor/<ip>.stamp`) with a 
  6 h re-alert interval → no radio silence, no spam.
- No role-specific weak point: each host observes every other host, so
  **any 2 survivors still alert for the others**. A dead host is silent by
  definition; if a whole VPS region went dark at once, the home hosts
  still alert requesting it.
- Detects "service dead but host alive" only for services already covered
  by onFailure wiring — for *host-*death, which is exactly the gap.
- Cost per host: milliseconds of ICMP every 5 min, zero new daemons, all
  config in git.

Caveat: single-IP checks can be fooled by mesh partial partitions; the
2-peer cross-check below closes that without cost.

### #2 right-sized — same timers + ONE small piece of state: Gatus pair

If the operator wants dashboards and history (not just telegram pings):

- `services.gatus` on **woody + mrpotatohead** (both are on 24/7 power, not
  the 1.8GB host): each has `endpoints` for every host 
  (`icmp://10.0.0.x` + TCP probe on the nebula ports of the few services), 
  `alerting.telegram` (token/id from `environmentFile` sops file), 
  `storage.type=sqlite`, 5m interval, `failure-threshold=3`, 
  `send-on-resolved=true`; the two instances also endpoint-watch each
  other (`http://10.0.0.3:8080` etc.) — watcher mortality included.
  *No* `override telegram` alert needed unless per-endpoint tuning.
- The cheap-timer from #1 can then be retired OR kept as noise insurance;
  keeping it costs nothing at steady state.
- Caveats (from source): expect ~20–60MB RSS per gatus (README claims
  "negligibly small"; verify with `systemd-cgtop`); ICMP grant is built 
  into the module (`CAP_NET_RAW` figure); concurrency semantics mean
  5m intervals don't turn the dashboard into real-time — fine for
  neglect detection.

### What to skip (YAGNI)

- Uptime Kuma: same problem class as gatus, heavier runtime, config lives
  in its DB instead of git — the losing twin of #2.
- healthchecks self-hosting: superb at *cron/task* monitoring (bingo for
  alerting on the daily borg jobs? already covered by onFailure wiring).
  It's the wrong shape for host absence because it moves every host to
  push, and its telegram path wants an inbound webhook. Baseline
  documented, not chosen.
- alertmanager cluster / 2× prometheus with rules: real but the fleet
  doesn't yet scrape more than woody+fritz (`observability-stack.md`);
  before adding two TSDBs, wire exporters. A migration to metrics-based
  absence can *follow* if the fleet grows — the gatus endpoints already
  correlate one-to-one with future `up{instance}` rules.
- VictoriaMetrics, Netdata, Thanos-class in-fleet: storage/scale wins for 
  fleets 10–100× this size; jessie pays real RAM for them.
- Beszel: would be the right pick if the ask were "metrics + container
  stats + nice dashboard" rather than "notice silence"; second-hub story
  is not gossip-federated, and the alert state sits in the hub DB. Revisit
  if a juicy dashboard matters.
- **Retire Zabbix-woody** (`services.zabbixWeb/zabbixAgent`, woody only,
  nothing else reports into it) when the replacement lands.

## Open questions for the operator

1. Are dashboards wanted at all, or is Telegram enough? (decides #1 vs #2)
2. For buzz: absence detection will fire a *routine noise* telegram here
   ("buzz silent") since it is offline by policy — either keep buzz in a
   separate expected-offline list per host, or wire the check to send 
   only if the mesh endpoint list excludes it. The roster in
   `global/constants.nix` is the natural place to encode that state.
3. Are the two home hosts (woody on the house LAN, jessie 1-core/1.8GB at
   home; mrpotatohead on Ionos, buzz/potato VPSes elsewhere) sharing a
   provider-availability fate? If two providers only, the gatus pair
   should be (woody, mrpotatohead) as proposed; jessie could host the
   third-opinion timer script at ~0 RAM cost but should not carry
   `services.gatus` if its own load is marginal.
4. Should the checks run over public endpoints as well as mesh? A mesh-only
   check can't distinguish "host dead" from "nebula dead"; a public-side
   SSH-probe from a co-located VPS (e.g. mrpotatohead→buzz public IP)
   gives the second opinion — one extra endpoint per host in gatus, or 
   one more timer line in the pinch-fork.
