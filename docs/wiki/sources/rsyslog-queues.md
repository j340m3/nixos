# Source: rsyslog — queues, disk assistance, crash durability

- URLs:
  - https://docs.rsyslog.com/doc/concepts/queues.html
  - https://docs.rsyslog.com/doc/configuration/modules/imfile.html
- Captured: 2026-11-04
- Type: official docs (rsyslog)
- Versions: rsyslog 8.x; the local fleet already runs rsyslog on woody.

## Key extracts

- Queue types: **in-memory (FixedArray/LinkedList)**, **disk-assisted (DA)**
  and **pure disk**. DA queues use memory and spill to disk when
  `queue.highWaterMark` is reached.
- **DA is not crash-durable for the in-memory portion.** `queue.saveOnShutdown`
  only covers an orderly shutdown. For crash durability the docs point to a
  pure `queue.type="Disk"` plus `queue.checkpointInterval` (and
  `queue.syncqueueFiles`) so queue state is fsynced.
- DA queues are unlimited unless `queue.maxDiskSpace` is set; a full queue
  **throttles reliable inputs** (TCP) but **not UDP**, which keeps dropping.
- `imfile` tails text files and can persist file offsets/state, so a
  file-only source can be shipped without rewriting the application.
- Queue files live wherever `queue.workDirectory`/`queue.spoolDirectory`
  points; on NixOS that must be a writable persistent path, not `/run`, if
  the queue is meant to survive reboot.

## Relevance

The current sender setup is journald → rsyslog over TCP. Careful queue
configuration (pure disk, bounded, persistent spool) is the cheapest way to
get real at-least-once delivery from laptops and servers without adding a new
agent.

## Caveats

- Pure disk queues trade throughput/latency for durability; fsync cadence is
  a config choice, so "durable" still has a bounded window.
- UDP syslog has no acknowledgement; do not treat it as reliable regardless
  of queue settings.
