# Source: OpenObserve — architecture, HA, retention, alerts

- URLs:
  - https://openobserve.ai/docs/architecture.md
  - https://openobserve.ai/docs/user-guide/data-processing/streams/stream-details/
  - https://openobserve.ai/docs/user-guide/data-processing/streams/extended-retention/
  - https://openobserve.ai/docs/user-guide/alerts/ (redirects to
    `/docs/user-guide/analytics/alerts/`)
- Captured: 2026-11-04
- Type: official docs (vendor)
- Versions: candidate 1.0.4 (released 2026-09-24); current 1.1.2 at capture.
  Docs are unversioned `latest`, so re-check against the pinned release.

## Key extracts

- Default single-node deployment stores metadata in **SQLite** and data on
  **local disk**; it supports a single node without external dependencies.
- HA requires **Kubernetes**, **object storage**, **PostgreSQL** and
  **NATS**, plus at least one each of Router, Ingester, Compactor, Querier and
  Scheduler. HA **does not support local disk** storage.
- Ingester path: WAL + memtable, persisted to **Parquet**; the compactor
  enforces retention over the Parquet files.
- Retention: stream-level "Data Retention in days"; if unset, the **global
  default is 3650 days** (10 years). Extended retention can pin selected time
  ranges for an additional 3,650 days, but only for data that still exists.
- Alerts: scheduled, real-time and composite (boolean combinations of other
  alerts). **Anomaly detection is Enterprise self-hosted only.** Destinations
  are webhooks/email/other endpoints; composite alerts exist to reduce noise.
- Vendor performance claim: a single node can ingest ~31 MB/s (~2.6 TB/day)
  on an Apple M2. **Mark as a vendor claim**, not an independent benchmark,
  and not measured on this fleet's hardware or log mix.

## Relevance

OpenObserve is the only candidate that is a single self-contained binary with
no JVM/OpenSearch/MongoDB, which fits woody's RAM. But it is young, the docs
are unversioned, and the default retention would fill the disk unless
explicitly set.

## Caveats

- Single-node SQLite + local disk is not an HA configuration; losing woody
  loses the store (the rsyslog archive remains the system of record).
- Parquet + WAL + compaction is a different durability model from rsyslog's
  file-per-program archive.
