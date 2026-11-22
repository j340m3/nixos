# Store-and-forward logging

How logs survive the gap between "the application wrote a line" and "woody
has it", especially for laptops that sleep, roam or stay offline, and for
file-only sources.

Sources: [S1](../sources/rsyslog-queues.md) (rsyslog queues/imfile),
[S2](../sources/vector-buffering.md) (Vector), [S3](../sources/alloy-loki-write.md)
(Alloy), [S4](../sources/systemd-journald.md) (journald/journal-upload),
[S5](../sources/loki-retention-architecture.md) (Loki ingest),
[S6](../sources/nixos-logging-modules.md) (local setup).

## The three layers

1. **Producer buffer** — where the line lives before the shipper reads it:
   journald (RAM or disk), an application log file, or a container log.
2. **Shipper buffer** — the agent's queue: in-memory, disk-assisted, or a
   crash-safe WAL.
3. **Transport + receiver** — how the line is acknowledged and where it is
   persisted.

A stack is only as durable as its weakest layer. On this fleet the producer
layer is currently the weakest: senders run `Storage=volatile`, i.e. the
journal is under `/run/log/journal` and disappears on reboot
([S4](../sources/systemd-journald.md)). Everything forwarded before the
reboot is safe; everything after the last successful send is gone.

## Buffer comparison

| Tool | Default | Crash-durable? | Bounded? | Notes |
|---|---|---|---|---|
| journald | volatile (`/run`) | no | `SystemMaxUse` (10% of FS, cap 4 GiB) | persist to `/var/log/journal` to survive reboot ([S4](../sources/systemd-journald.md)) |
| rsyslog memory queue | in-memory | no | `queue.maxDiskSpace` only for disk | fast, loses everything on crash ([S1](../sources/rsyslog-queues.md)) |
| rsyslog disk-assisted | memory + spill | **no** for the memory part | unlimited unless capped | `saveOnShutdown` covers orderly shutdown only ([S1](../sources/rsyslog-queues.md)) |
| rsyslog pure disk | disk | yes, with checkpointing | `maxDiskSpace` | `queue.checkpointInterval` / `syncqueueFiles` set the window ([S1](../sources/rsyslog-queues.md)) |
| Vector memory | 500 events | no | per-sink | ([S2](../sources/vector-buffering.md)) |
| Vector disk | WAL | yes, ~500 ms fsync window | rigid max size | exits on disk I/O error ([S2](../sources/vector-buffering.md)) |
| Alloy `loki.write` | memory batch (1 s / 1 MiB) | no | retry-bounded | WAL is experimental and off ([S3](../sources/alloy-loki-write.md)) |

Two practical rules follow. First, "disk-assisted" is not "durable"; if a
line must survive a power cut, use a pure disk queue or a WAL and accept the
fsync window. Second, a buffer without a size cap can fill the disk and take
down the host — set `queue.maxDiskSpace` / Vector max size explicitly,
especially on woody.

## Transport semantics

- **UDP syslog** has no acknowledgement and no backpressure. When a queue
  fills, UDP keeps dropping; a durable queue buys nothing ([S1](../sources/rsyslog-queues.md)).
- **TCP syslog** applies backpressure: a full receiver queue stalls the
  sender instead of dropping. That is preferable for logs but can block the
  application if it logs synchronously.
- **RELP** adds application-level acknowledgements on top of TCP, so the
  sender can release a queued message only after the receiver has persisted
  it. This is the rsyslog-native way to get true at-least-once delivery.
- **HTTP push** (Loki, OpenObserve, journal-upload) acknowledges at the API
  level, but the durability of that ack depends on the receiver's quorum and
  flush policy ([S5](../sources/loki-retention-architecture.md)).
- **journal-upload** posts raw journal entries over HTTP(S) (default port
  19532) and resumes from a cursor; it has no long-outage buffer of its own
  beyond the journal it reads ([S4](../sources/systemd-journald.md)).

## Laptops: energy, timeliness, and the offline case

Laptops change the calculus in four ways.

1. **Sleep loses timers.** A batching shipper that flushes every N seconds
   simply does not run while suspended. On resume, the journal/queue must
   still hold the lines; volatile journald does not ([S4](../sources/systemd-journald.md)).
2. **Wakeups cost battery.** An always-on agent that wakes per line is the
   worst case. Batching (rsyslog queue batching, Vector batches, Alloy's 1 s
   `batch_wait`) reduces wakeups, but every second of batching is a second of
   potential loss on a crash ([S3](../sources/alloy-loki-write.md)).
3. **Disk writes cost battery and wear.** Persisting the journal or a disk
   queue means continuous small writes. Size `SystemMaxUse`/`maxDiskSpace`
   deliberately and prefer a bounded buffer over an unbounded one.
4. **Offline is normal.** A laptop may be away for days. The producer buffer
   must cover the longest expected absence, or the design must accept gaps.
   This is a capacity decision, not a tuning detail: a 4 GiB journal cap is a
   few days of verbose logs on a busy desktop.

Timeliness trade-off: immediate forwarding gives the freshest data but the
most wakeups; queue-based batching gives fewer wakeups and better outage
tolerance but a larger crash window. For this fleet, a **pure disk queue with
a short checkpoint interval and a bounded size** is the best compromise for
laptops that must keep logs across suspend, and it is also the only rsyslog
mode that is actually crash-durable ([S1](../sources/rsyslog-queues.md)).

Privacy caveat: a persistent local journal or queue is a second copy of
potentially sensitive logs on a portable device. If laptop disks are not
encrypted, prefer a small capped journal over a large one, and rely on
forwarding plus the woody archive.

## File-only sources

Some services write only to a file and never to the journal. rsyslog `imfile`
tails those files and can persist offsets, so they can join the same pipeline
without changing the application ([S1](../sources/rsyslog-queues.md)). The
existing dynafile layout already materialises one file per (host, program),
which makes the archive a complete inventory of file-only sources
([S6](../sources/nixos-logging-modules.md)).

The trade-off is that `imfile` is a tail, not a transaction: rotation must be
handled (`imfile` re-opens on inode change), and a line written but not yet
read is only as safe as the file itself.

## Recommended sender profile

For this fleet, per host:

- journald `Storage=persistent` with a small `SystemMaxUse` (laptops) or
  `volatile` plus immediate forwarding (always-on servers, accepting the
  reboot gap);
- rsyslog `omfwd` over TCP (or RELP where the receiver supports it) with
  `queue.type="Disk"`, `queue.maxDiskSpace` capped, a short checkpoint
  interval, and `action.resumeRetryCount="-1"`;
- `imfile` for any file-only service, with the same queue;
- a silence watchdog on woody (already exists) so a host that stops sending
  is visible even when its own logs are lost.

This is the sender half of the hybrid recommended in
[log analyzer stack choice](../syntheses/log-analyzer-stack-choice.md).
