# Source: Grafana Alloy — `loki.write` buffering and WAL

- URL: https://grafana.com/docs/alloy/latest/reference/components/loki/loki.write/
- Captured: 2026-11-04
- Type: official component reference (Grafana Labs)
- Versions: reference for Alloy 1.17.1 (candidate) and 1.21.3 (current at
  capture). Version-sensitive: the `wal` and `queue_config` blocks are marked
  experimental.

## Key extracts

- Each endpoint has an in-memory queue. Defaults: `batch_wait` **1s**,
  `batch_size` **1 MiB**, `max_retries` **10**.
- A `wal` block exists but is **experimental** and **disabled by default**
  (`enabled = false`); enabling it requires
  `stability.level = "experimental"`. The `queue_config` block is likewise
  experimental.
- Therefore an Alloy agent is **not durable by default**: a crash or power
  loss can lose whatever is in the in-memory batch/queue (up to the retry
  window/queue capacity).
- The component batches and retries; it does not provide disk-backed
  at-least-once delivery unless the experimental WAL is enabled.

## Relevance

If Alloy is the shipper for a Loki stack, sender-side durability is weaker
than the existing rsyslog path unless the experimental WAL is turned on and
tested. This matters for laptops that sleep and for woody's single durable
copy requirement.

## Caveats

- Experimental features can change without a deprecation cycle.
- The docs do not promise fsync semantics for the WAL; do not assume
  crash-consistency without a test.
