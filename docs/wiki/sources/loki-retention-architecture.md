# Source: Grafana Loki — retention, architecture, TSDB, alerting

- URLs:
  - https://grafana.com/docs/loki/latest/operations/storage/retention/
  - https://grafana.com/docs/loki/latest/get-started/architecture/
  - https://grafana.com/docs/loki/latest/operations/storage/tsdb/
  - https://grafana.com/docs/loki/latest/alert/
- Captured: 2026-11-04
- Type: official docs (Grafana Labs)
- Versions: governs Loki 3.7.x; 3.7.8 released 2026-09-17, 3.7.9 current
  2026-10-20. Behaviour below is from `latest` docs at capture.

## Key extracts

- **Retention is off by default.** `compactor.retention-enabled` is unset, so
  logs are kept indefinitely unless retention is configured. Enabling it
  requires `retention_enabled: true` and a `delete_request_store` (the object
  store that holds delete requests).
- Retention needs a **24h index period** (TSDB/shipper setups); retention
  processing runs on the compactor every `compaction-interval` + 10m (default
  interval 10m, so ~15m cadence).
- Chunk deletion is **asynchronous**: chunks are removed after
  `retention_delete_delay` (default **2h**). Retention marker files must live
  on persistent disk (compactor working directory), or deletes are lost.
- Retention changes are **not retroactive**, and `retention_stream.period`
  has a **24h minimum**.
- Architecture: single-binary or simple-scalable (read/write/backend) or
  microservices. The distributor writes to ingesters and waits for a quorum
  determined by the replication factor; index and chunks ultimately live in
  object storage via the TSDB/BoltDB shipper. No full-text index — label
  indexes only.
- TSDB is the recommended index since 2.8: compact single index file, no
  index cache; query sharding targets ~300–600 MB per shard
  (`tsdb_max_bytes_per_shard` default 600 MB).
- Alerting: the **ruler** evaluates Prometheus-compatible rules with LogQL
  expressions and sends firing alerts to `alertmanager_url`. Alert
  evaluation state is in memory (a restart re-evaluates from scratch); there
  is no built-in grouping, inhibition or digest.

## Relevance

Loki is a search/alert engine over labels, not a report generator. Its default
"keep forever" retention is a disk-exhaustion hazard on a 225 GiB host with
~11 GiB free, and the 2h delete delay must be budgeted on top of live data.

## Caveats

- Docs describe the latest release; exact defaults can drift between minor
  versions. Pin behaviour to the deployed 3.7.x.
- Ingestion acknowledgement is quorum-based, not fsync-per-record; durability
  ultimately depends on the object store and on the shipper's flush interval.
