# Log analysis stacks

Comparison of the candidate log analysis/reporting stacks for the ~10-host
NixOS home fleet, with reporting quality and reliability ranked above
dashboards.

Sources: [S1](../sources/loki-retention-architecture.md) (Loki),
[S2](../sources/alloy-loki-write.md) (Alloy), [S3](../sources/graylog-compatibility.md)
(Graylog), [S4](../sources/openobserve.md) (OpenObserve),
[S5](../sources/vector-buffering.md) (Vector), [S6](../sources/clickhouse-ttl.md)
(ClickHouse), [S7](../sources/opensearch-ism.md) (OpenSearch),
[S8](../sources/rsyslog-queues.md) (rsyslog), [S9](../sources/prometheus-alertmanager.md)
(Alertmanager), [S10](../sources/grafana-alerting-reporting.md) (Grafana),
[S11](../sources/systemd-journald.md) (journald),
[S12](../sources/nixos-logging-modules.md) (local repo/nixpkgs).

## Fixed constraints

- ~10 NixOS hosts, 4 forwarding to woody; woody is the only always-on log
  host and the only durable copy. Senders run journald **volatile**; woody
  writes `/persist/rsyslog/<host>/<program>.log` + `messages.log`, rotates
  weekly to NAS (`rotate=8`, compressed) ([S12](../sources/nixos-logging-modules.md)).
- woody: 6 cores, 7.5 GiB RAM (~1.9 GiB available), 225 GiB disk with ~11 GiB
  free, already running Grafana + Prometheus (task brief, 2026-11-04).
- Required outputs: automated sentinel, daily Telegram digest, immediate
  alerts, on-demand CLI over **all** logs including file-only sources.
- Everything local; logs must stay under `/persist`.

## Candidate matrix

| Stack | Store | Ingest | Retention | Alerting | Digest | Footprint risk |
|---|---|---|---|---|---|---|
| Loki 3.7.8 + Alloy 1.17.1 + Grafana | chunks + TSDB index (object store or local FS) | HTTP push; Alloy | **off by default**; compactor, ~2 h delete lag ([S1](../sources/loki-retention-architecture.md)) | LogQL ruler → Alertmanager ([S1](../sources/loki-retention-architecture.md)) | no; Grafana reports are Enterprise ([S10](../sources/grafana-alerting-reporting.md)) | medium (query/ingester RAM) |
| Graylog 6.1.8 + OpenSearch 3.5 | OpenSearch indices + MongoDB | GELF/syslog/beats | index-set max count; delete/close/export ([S3](../sources/graylog-compatibility.md)) | event definitions + notifications | paid reporting path | **unsupported combo**; very high |
| OpenObserve 1.0.4 | SQLite + local Parquet (single node) | HTTP/OTLP | stream days; global default **3650 d** ([S4](../sources/openobserve.md)) | scheduled / real-time / composite alerts | external cron needed | low–medium |
| Elastic/OpenSearch + Dashboards + Vector | Lucene indices | bulk API | ISM, 5-min job, stalls when red ([S7](../sources/opensearch-ism.md)) | Dashboards alerts / Alertmanager | external | very high |
| Vector + ClickHouse + Grafana | MergeTree parts | Vector sink, disk WAL ([S5](../sources/vector-buffering.md)) | TTL during merges, ~4 h ([S6](../sources/clickhouse-ttl.md)) | Grafana alerting | external | medium–high |
| Custom analyzer over rsyslog archive | existing files + SQLite state | rsyslog → files | logrotate to NAS ([S12](../sources/nixos-logging-modules.md)) | cron + Telegram | native | **lowest** |

## Reliability and durability

Durability has three independent layers: sender buffer, transport
acknowledgement, and receiver storage. Most candidate comparisons only discuss
the third.

- **Senders.** journald volatile loses everything on reboot ([S11](../sources/systemd-journald.md)).
  Alloy's `loki.write` WAL is experimental and off by default, so its default
  delivery is in-memory batching (1 s / 1 MiB / 10 retries)
  ([S2](../sources/alloy-loki-write.md)). rsyslog disk-assisted queues are
  **not crash-durable** for the memory portion; only pure `queue.type="Disk"`
  with checkpointing is ([S8](../sources/rsyslog-queues.md)). Vector has the
  strongest disk buffer (WAL, ~500 ms fsync, checksum recovery) but exits on
  disk I/O errors and its `overflow` mode is explicitly not production-ready
  ([S5](../sources/vector-buffering.md)).
- **Transport.** UDP syslog has no acknowledgement and keeps dropping when a
  queue is full; TCP applies backpressure; RELP adds application-level acks.
  Loki's distributor waits for an ingester quorum ([S1](../sources/loki-retention-architecture.md));
  OpenSearch/Graylog acknowledge bulk writes; ClickHouse acknowledges inserts
  but merges/TTL run later ([S6](../sources/clickhouse-ttl.md)).
- **Receiver.** Only the rsyslog file archive is independent of a database
  process. Every candidate store on woody shares the same disk and the same
  failure domain; none of them creates a second copy. The NAS rotation is the
  real backup ([S12](../sources/nixos-logging-modules.md)).

> CONTRADICTION: The candidate brief assumes "Graylog 6.1.8 + OpenSearch 3.5"
> is a viable pairing. Graylog's compatibility matrix supports only OpenSearch
> 1.1.x–2.15.x for 6.1.x, and an upstream issue quotes the docs warning that
> installing 3.0+ "will break your instance" ([S3](../sources/graylog-compatibility.md)).
> Treat the pairing as unsupported, not merely untested.

## Retention semantics

Retention is where "we keep logs for N days" usually turns out to be false.

| System | Configured as | Enforcement lag | Retroactive? |
|---|---|---|---|
| Loki | `retention_enabled` + `delete_request_store`; min period 24 h ([S1](../sources/loki-retention-architecture.md)) | compactor ~15 min; chunk delete after 2 h | no |
| Graylog | max indices per index set, strategy delete/close/export ([S3](../sources/graylog-compatibility.md)) | master background thread | n/a |
| OpenObserve | stream retention days; default global 3650 d ([S4](../sources/openobserve.md)) | compactor over Parquet | no (extended retention only forward) |
| ClickHouse | table/column `TTL` ([S6](../sources/clickhouse-ttl.md)) | only during merges, ~4 h default | yes, next merge |
| OpenSearch | ISM policy ([S7](../sources/opensearch-ism.md)) | 5-min job; stalls while red | template only for new indices |
| rsyslog archive | logrotate weekly, `rotate=8` ([S12](../sources/nixos-logging-modules.md)) | weekly | n/a |

Two consequences for woody: (a) every store needs headroom equal to the
retention window **plus** the deletion lag, and (b) a full disk is the normal
failure mode, not an exotic one. With ~11 GiB free, a multi-week store plus
merge/compaction scratch is not safe before disk cleanup.

## Reporting and alerting

The fleet needs four different outputs, and no candidate provides all four:

1. **Sentinel** (silence/coverage detection). The existing watchdog already
   does this at the file level ([S12](../sources/nixos-logging-modules.md)).
2. **Daily digest** (top errors, new patterns, per-host counts). None of the
   OSS stacks ships this: Grafana reports are Enterprise
   ([S10](../sources/grafana-alerting-reporting.md)), Loki's ruler only emits
   alerts and keeps evaluation state in memory ([S1](../sources/loki-retention-architecture.md)),
   OpenObserve alerts are per-condition and need an external scheduler for a
   digest ([S4](../sources/openobserve.md)).
3. **Immediate alerts.** Loki ruler / Grafana / OpenObserve can all evaluate
   conditions. Delivery quality is best delegated to Alertmanager, which has
   grouping, inhibition, silences and native HA ([S9](../sources/prometheus-alertmanager.md)).
4. **On-demand CLI.** Loki needs LogQL; Graylog/OpenObserve need the UI or
   API; ClickHouse is SQL; the file archive is grep/awk. For a small fleet,
   grep over plain files is a feature, not a limitation.

Telegram specifics: Grafana's contact point caps messages at 4096 UTF-8
characters and truncation can fail with a parse mode set
([S10](../sources/grafana-alerting-reporting.md)). A digest must therefore be
chunked or sent as a file, regardless of stack.

## Footprint and sizing

- **Graylog + OpenSearch + MongoDB** is the heaviest option: three daemons,
  JVM heaps, Lucene segment merges and a database. On a host with ~1.9 GiB
  available alongside Prometheus/Grafana this is not realistic; it is also
  the option with a version-matrix blocker ([S3](../sources/graylog-compatibility.md)).
- **Loki** is lighter at rest but ingester memory scales with active streams,
  and a single-binary filesystem deployment keeps chunks and index on local
  disk — the "all data in object storage" description only holds when an
  object store is configured ([S1](../sources/loki-retention-architecture.md)).
- **OpenObserve** is the lightest full stack (single process, SQLite +
  Parquet, no JVM), but its default retention would keep data for 3650 days
  and must be changed immediately ([S4](../sources/openobserve.md)).
- **Vector + ClickHouse** gives the best compression/query ratio, but
  ClickHouse is another server with merge amplification and a 4 h TTL lag
  ([S6](../sources/clickhouse-ttl.md)).
- No independent benchmark on this hardware exists in the collected sources.
  Any number quoted from vendors (e.g. OpenObserve's ~31 MB/s on an M2) is a
  vendor claim ([S4](../sources/openobserve.md)).

## Distributed / HA options

True HA is out of reach for this fleet and is not the right goal:

- Loki HA means replicated ingesters plus object storage; simple-scalable on
  one host is still one failure domain ([S1](../sources/loki-retention-architecture.md)).
- OpenObserve HA requires Kubernetes, object storage, PostgreSQL, NATS and
  every service role; local disk is unsupported in HA
  ([S4](../sources/openobserve.md)).
- Graylog HA means multiple Graylog nodes plus an OpenSearch cluster with
  dedicated masters; MongoDB replica set on top ([S3](../sources/graylog-compatibility.md)).
- ClickHouse replication needs Keeper and at least two replicas
  ([S6](../sources/clickhouse-ttl.md)).

For 10 hosts, durability should come from **store-and-forward on the sender +
the rsyslog archive + NAS rotation**, not from replicating a search cluster.
See [store-and-forward logging](store-and-forward-logging.md).

## NixOS integration

Every mainstream option has a module at the pinned revision: rsyslogd,
vector, loki, alloy, grafana, prometheus, clickhouse, mongodb, graylog,
victorialogs ([S12](../sources/nixos-logging-modules.md)). OpenObserve has no
module and would be a container/unit. The Graylog module defaults to
`graylog-6_0` and only wires `elasticsearchHosts`, so a 6.1.8 pin is a local
override and the module cannot validate the OpenSearch version
([S12](../sources/nixos-logging-modules.md)).

Integration is therefore not a differentiator; RAM, disk and report
generation are.

## Recommendation

See [log analyzer stack choice](../syntheses/log-analyzer-stack-choice.md):
keep rsyslog as the system of record, make sender queues crash-durable, and
put a small custom analyzer + Alertmanager/Telegram delivery in front of the
archive; treat Loki as an optional search layer, not the reporting layer.
