# Log analyzer stack choice — 2026-11-04

Recommendation for turning the existing rsyslog archive into automated
reporting (sentinel + daily Telegram digest + immediate alerts + on-demand
CLI) for the ~10-host NixOS fleet, without turning woody into a search
cluster.

Evidence: [stacks](../concepts/log-analysis-stacks.md),
[store-and-forward](../concepts/store-and-forward-logging.md), and the source
pages cited there. Citation keys: [S1](../sources/loki-retention-architecture.md)
Loki, [S2](../sources/alloy-loki-write.md) Alloy,
[S3](../sources/graylog-compatibility.md) Graylog,
[S4](../sources/openobserve.md) OpenObserve,
[S5](../sources/vector-buffering.md) Vector,
[S6](../sources/clickhouse-ttl.md) ClickHouse,
[S7](../sources/opensearch-ism.md) OpenSearch ISM,
[S8](../sources/rsyslog-queues.md) rsyslog,
[S9](../sources/prometheus-alertmanager.md) Alertmanager,
[S10](../sources/grafana-alerting-reporting.md) Grafana,
[S11](../sources/systemd-journald.md) journald,
[S12](../sources/nixos-logging-modules.md) local repo/nixpkgs.

## Recommendation

**Adopt the hybrid: keep rsyslog as the system of record, make sender queues
crash-durable, and put a small custom analyzer in front of the archive.
Treat Loki/Grafana as an optional search layer, not as the reporting layer.**

```
senders (journald + rsyslog pure-disk queue, TCP/RELP, imfile for file-only)
        │
        ▼
woody: /persist/rsyslog/<host>/<program>.log + messages.log   ← system of record
        │                                   │
        │ weekly logrotate → NAS            │ tail incrementally
        │                                   ▼
        │                        analyzer (state in SQLite, /persist)
        │                          ├─ sentinel: per-host/program silence
        │                          ├─ digest: daily Telegram (chunked)
        │                          ├─ alerts: rate/pattern thresholds
        │                          └─ CLI: query/report on demand
        │
        └─ optional later: Alloy → Loki → Grafana (ad-hoc search only)
```

Delivery can go direct to the Telegram Bot API for the digest, and through
Prometheus Alertmanager for machine alerts if grouping/inhibition/silences
are wanted — Alertmanager already provides dedup, grouping, routing,
inhibition and native HA, and is a single small binary
([S9](../sources/prometheus-alertmanager.md)). Do not make Grafana reporting
part of the critical path: scheduled reports are Enterprise-only
([S10](../sources/grafana-alerting-reporting.md)).

The analyzer is deliberately boring: read new bytes from the existing
per-host/per-program files, keep offsets and aggregates in SQLite, emit text.
No new daemon, no JVM, no index to corrupt. The archive already covers
file-only sources because every (host, program) pair materialises a file
([S12](../sources/nixos-logging-modules.md)); `imfile` handles any source
that only writes a file ([S8](../sources/rsyslog-queues.md)).

## Why this wins on the stated criteria

| Criterion | Hybrid | Best full stack |
|---|---|---|
| Reporting quality (digest is the product) | exact output, no edition gate | none ship an OSS digest ([S10](../sources/grafana-alerting-reporting.md), [S4](../sources/openobserve.md)) |
| Reliability | one durable file path, already proven; sender queues fixable ([S8](../sources/rsyslog-queues.md)) | adds a database whose loss is a second failure mode |
| Footprint on woody (~1.9 GiB free, ~11 GiB disk) | tens of MiB | Loki medium, Graylog/OpenSearch/ClickHouse heavy ([S1](../sources/loki-retention-architecture.md), [S3](../sources/graylog-compatibility.md)) |
| Retention | logrotate → NAS, already working ([S12](../sources/nixos-logging-modules.md)) | every store has a lag and a default that must be changed ([S1](../sources/loki-retention-architecture.md), [S4](../sources/openobserve.md), [S6](../sources/clickhouse-ttl.md)) |
| Ad-hoc CLI | grep/awk on plain files | LogQL/SQL/UI ([S1](../sources/loki-retention-architecture.md), [S6](../sources/clickhouse-ttl.md)) |
| HA | NAS copy + watchdog | real HA needs K8s/object store/replicas ([S4](../sources/openobserve.md)) |

The decisive asymmetry: the fleet's requirement is *reporting*, and the OSS
stacks are *search* products. Adding a stack adds a second copy of the data
and a new failure mode without producing the daily digest.

## Why not each candidate

- **Loki 3.7.8 + Alloy 1.17.1 + Grafana.** Retention is **disabled by
  default**, deletes lag ~2 h, and changes are not retroactive
  ([S1](../sources/loki-retention-architecture.md)); Alloy's WAL is
  experimental and off, so the default agent is in-memory
  ([S2](../sources/alloy-loki-write.md)); the ruler only emits alerts, and
  Grafana OSS cannot schedule reports ([S10](../sources/grafana-alerting-reporting.md)).
  It is still the best *search* layer and the natural phase-3 pilot.
- **Graylog 6.1.8 + OpenSearch 3.5.** Unsupported combination: 6.1.x tops
  out at OpenSearch 2.15.x, and 3.x is documented as breaking the instance
  ([S3](../sources/graylog-compatibility.md)). Even with a supported pair it
  is the heaviest stack (Graylog JVM + OpenSearch JVM + MongoDB) and the
  reporting/archiving path is paid.
- **OpenObserve 1.0.4.** The lightest full stack and the only single-process
  option (SQLite + Parquet, no JVM) ([S4](../sources/openobserve.md)).
  It also has no NixOS module at the pin, unversioned docs, and HA requires
  Kubernetes + object storage + PostgreSQL + NATS
  ([S12](../sources/nixos-logging-modules.md), [S4](../sources/openobserve.md)).
  Worth a pilot *after* disk cleanup if a UI is wanted.
- **Elastic/OpenSearch + Dashboards + Vector.** Most moving parts, ISM
  retention stalls when the cluster is red, and ISM templates do not apply to
  existing indices ([S7](../sources/opensearch-ism.md)). Disproportionate for
  10 hosts.
- **Vector + ClickHouse + Grafana.** Best compression and SQL, and Vector has
  the strongest disk buffer ([S5](../sources/vector-buffering.md)). But
  ClickHouse adds a server with merge amplification and ~4 h TTL lag
  ([S6](../sources/clickhouse-ttl.md)), and Grafana still does not produce
  the digest. A good second-phase search store, not a first-phase reporting
  tool.
- **Minimal custom analyzer alone (no rsyslog changes).** Cheapest, but
  leaves the real reliability hole: volatile journals and non-durable
  disk-assisted queues ([S11](../sources/systemd-journald.md),
  [S8](../sources/rsyslog-queues.md)). Fix the senders first.

> CONTRADICTION: OpenObserve's own docs set the **global default retention to
> 3650 days**, while the candidate brief assumes a normal short retention
> window. Deploying it unconfigured on a host with ~11 GiB free would fill the
> disk ([S4](../sources/openobserve.md)).

## Strongest counter-argument

The hybrid is bespoke code, and bespoke code rots. A single-binary Loki is
already one `services.loki.enable` away, Grafana is already running, and
LogQL plus Grafana gives exploration, dashboards and alert rules that a
Python script will never match; the "reporting gap" can be closed with one
scheduled query and a webhook. On a quiet 10-host fleet the data volume is
small, so a tightly capped Loki (short retention, filesystem storage) might
cost less than maintaining an analyzer.

This is the honest trade-off: **if ad-hoc exploration and visual debugging
matter more than a polished digest, Loki wins.** The rebuttal is that the
brief ranks reporting quality and reliability first, the disk is at ~95%,
and Loki's retention defaults are actively dangerous until configured
([S1](../sources/loki-retention-architecture.md)). The hybrid can be built
first and a Loki pilot added later without rewriting the archive; the reverse
(order a stack, then discover the digest is missing) is harder to undo.

## Evaluation plan

1. **Phase 0 — disk.** Free meaningful space on woody (target: enough for
   the retention window plus deletion lag plus 20% scratch). No store is
   safe before this.
2. **Phase 1 — sender durability.** journald persistent with a bounded
   `SystemMaxUse`, rsyslog pure-disk queues with `maxDiskSpace` and a short
   checkpoint interval, RELP/TCP instead of UDP where possible
   ([S8](../sources/rsyslog-queues.md), [S11](../sources/systemd-journald.md)).
3. **Phase 2 — analyzer MVP.** Offsets + SQLite state; sentinel reuses the
   existing 48 h watchdog logic; digest chunked under Telegram's 4096-char
   limit ([S10](../sources/grafana-alerting-reporting.md)); alerts optionally
   routed through Alertmanager ([S9](../sources/prometheus-alertmanager.md)).
4. **Phase 3 — optional search pilot.** Loki single-binary with explicit
   `retention_enabled`, `delete_request_store`, a 24 h+ period and a hard
   disk budget; Alloy with the experimental WAL only if tested
   ([S1](../sources/loki-retention-architecture.md),
   [S2](../sources/alloy-loki-write.md)). Measure RSS and disk over two weeks
   before committing.

Decision gates: if Phase 3 stays under the disk/RAM budget **and** the
analyzer digest is the thing actually read, keep both — Loki for search, the
analyzer for reporting. If the fleet grows past ~50 hosts or needs multi-user
search, promote a real stack and retire the analyzer's query path.

## Key retention and HA facts

- Loki: retention off by default; compactor cadence ~15 min; chunk delete
  delay 2 h; 24 h minimum period; not retroactive
  ([S1](../sources/loki-retention-architecture.md)).
- Graylog: max indices per index set, delete/close/export on the master
  ([S3](../sources/graylog-compatibility.md)).
- OpenObserve: stream days, global default 3650 d
  ([S4](../sources/openobserve.md)).
- ClickHouse: TTL only during merges, `merge_with_ttl_timeout` 4 h
  ([S6](../sources/clickhouse-ttl.md)).
- OpenSearch ISM: 5-min job, stalls while red, templates only for new
  indices ([S7](../sources/opensearch-ism.md)).
- No candidate provides HA on this fleet without Kubernetes/object storage
  or a multi-node cluster; the NAS rotation is the real second copy
  ([S12](../sources/nixos-logging-modules.md)).

## Open uncertainties

- Graylog Open vs Enterprise feature split (scheduled reporting, archiving)
  could not be read from a machine-readable matrix; vendor pages are
  JS-rendered. Confirm before any Graylog pilot.
- Graylog Open's licence (source-available, not OSI) needs a legal check if
  it is ever shipped.
- OpenObserve docs are unversioned `latest`; 1.0.4 behaviour may differ from
  the pages cited.
- No independent benchmark exists for any candidate on woody's hardware;
  every throughput figure in the sources is a vendor claim
  ([S4](../sources/openobserve.md)).
- journald `SystemMaxUse` and rate-limit defaults are compile-time and may
  differ on NixOS; check the host.
