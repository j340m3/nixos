# Source: Vector — buffering model

- URL: https://vector.dev/docs/architecture/buffering-model/
- Captured: 2026-11-04
- Type: official docs (Datadog)
- Versions: general behaviour; no version pinned. Re-check against the
  packaged Vector release before deploying.

## Key extracts

- Sinks buffer in memory by default: **500 events** per sink unless
  configured otherwise.
- Disk buffers are WAL-like: writes are appended, periodically fsynced
  (documented cadence ~**500 ms**), checksummed and replayed after a crash.
  Buffer size has a rigid maximum; the docs describe a minimum on the order of
  hundreds of MiB (roughly 256 MiB) for disk buffers.
- On a disk I/O error Vector **forcefully exits** rather than silently
  dropping data; the process supervisor must restart it.
- The `overflow` buffer topology (spill from memory to disk) is documented as
  **not production-suitable** and gives no ordering guarantees.
- Buffers are per-sink, so fan-out multiplies disk usage.

## Relevance

Vector is the strongest general-purpose shipper of the candidates for
disk-backed at-least-once delivery, at the cost of an always-on Rust service
and buffer disk space. It is a viable front-end for ClickHouse or Loki.

## Caveats

- Disk buffering protects against downstream outages, not against the host
  dying before fsync (up to ~500 ms window).
- Buffer disk usage must be capped explicitly on woody.
