# rclone + Filen mount: request mechanics and knob effects

How a `type = filen` mount actually spends HTTP requests, and which knobs move
those costs. Basis: rclone **1.75.2** + `filen-sdk-go` **v0.0.39** (the repo's
nixpkgs pin) — [rclone-1.75.2-filen](../sources/rclone-1.75.2-filen.md),
[rclone-vfs-mount-flags](../sources/rclone-vfs-mount-flags.md),
[filen-service](../sources/filen-service.md). Version-sensitive.

## The cost model in one line

**Filen bills every file operation in 1 MiB HTTP round-trips plus one
per-path-segment metadata POST.** rclone cannot change the 1 MiB granularity
(the backend rejects other chunk sizes), so the only levers are *how many
streams* and *how many cached metadata answers*.

| Work | Requests | Lever |
|---|---|---|
| Read 1 GiB single-stream | 1024 GETs, strictly sequential | `--vfs-read-chunk-streams` (N → N parallel 1 MiB streams) |
| Write 1 GiB, file ≥256Mi, writeback | 1024 POSTs, 16 in flight | `--filen-upload-concurrency` (16 default), `--transfers` |
| Write 1 GiB, file <256Mi or `Put` path | 1024 POSTs, sequential | none (single stream) |
| Write any file | +1 `/v3/upload/done`, +2 metadata POSTs, +depth dir POSTs | `--dir-cache-time` (no, see below), directory cache |
| Resolve path / stat | 1 `POST /v3/dir/content` **per segment** | `--attr-timeout`, `--dir-cache-time` |
| List a directory | depth POSTs + 1 | `--dir-cache-time` |

Two structural consequences:

1. **Per-file throughput is latency-bound**, ≈ `1 MiB / RTT` per stream. With
   ~30 ms RTT that is ~30 MiB/s ceiling per file; the forum reports of ~3 MiB/s
   for crypt uploads are the pathological end of the same curve (one sequential
   stream through a WAN with a slower round trip).
2. **Small-file workloads are metadata-bound**, not bandwidth-bound: a 4 KiB
   upload costs a chunk POST + `upload/done` + 2 metadata POSTs + one
   dir-content POST per path segment.

## `--vfs-cache-mode` `writes` vs `full`

Both modes stream: neither downloads a file before serving it, so time-to-first
byte is the same. The difference is what happens to a **read-only** open.

- `writes` — "files opened for read only are still read directly from the
  remote"; write-only and read/write opens are buffered to disk and uploaded
  with retries. Nothing is written to the cache for a pure read.
- `full` — read-only opens are also cached, as **sparse** files. Rclone records
  which ranges were downloaded, so "if an application only reads the starts of
  each file, then rclone will only buffer the start of the file". It is
  documented as "otherwise identical to `--vfs-cache-mode writes`".

So the trade is disk for re-reads: `full` keeps every region ever read until
`--vfs-cache-max-age` (24h on these mounts) or until it hits
`--vfs-cache-max-size` / `--vfs-cache-min-free-space`. With no size cap (the
flag defaults to off), a bulk read of a large tree can fill the disk.
`writes` is the right mode for a read-once archive on a LAN; `full` is the right
mode when the same files are read repeatedly and the disk can absorb them. Do
not justify `writes` on latency — there is no latency difference. See the
[synthesis](../syntheses/filen-mount-tuning-change.md#sftp-cache-mode-writes-vs-full--a-disk-decision-not-a-latency-one).

## Read path under `--vfs-cache-mode=full`

```
app read → VFS cache file → vfscache downloader (window = --buffer-size,
            + --vfs-read-ahead on disk)
          → chunkedreader (--vfs-read-chunk-size, --vfs-read-chunk-streams)
          → filen Object.Open(RangeOption{start, start+len-1})
          → SDK ChunkedReader: one 1 MiB GET at a time
```

- `--vfs-read-chunk-size` **does** apply in full mode
  (`vfs/vfscache/downloaders/downloaders.go:549`), but it only sets how many
  bytes rclone asks for per `Open`. Filen then serves that range as
  `ceil(range/1MiB)` sequential GETs. **Changing 32M→128M (the new default) does
  not change the request count**, only the reopen/window bookkeeping. Treat it
  as neutral for this backend.
- `--buffer-size` is the RAM window in front of that stream; it smooths the
  1 MiB round-trips. 8Mi (vs 16Mi default) halves per-open memory and slightly
  shortens the read-ahead window. Neutral-to-mildly-negative on streaming
  throughput, mildly positive on memory.
- `--vfs-read-chunk-streams` (default 0 = sequential) is the **only** flag that
  multiplies single-file download throughput, because it makes rclone ask for
  several ranges concurrently, each of which becomes its own 1 MiB GET stream.
  Inferred from `fs/chunkedreader/parallel.go:76` + filen `Open`; not measured on
  this fleet.

## Write path under full mode

```
app write → cache file (dirty) → after close + --vfs-write-back idle
          → vfscache writeback (max --transfers concurrent files)
          → operations.Copy (vfs/vfscache/item.go:655)
             ├─ size <  --multi-thread-cutoff (256Mi): Object.Update → sequential 1 MiB POSTs
             └─ size >= 256Mi: OpenChunkWriter → 16 parallel 1 MiB POSTs (--filen-upload-concurrency)
```

- `--transfers` in a mount bounds **only** writeback concurrency
  (`vfs/vfscache/writeback/writeback.go:441`). It does not affect opens, reads,
  or the number of concurrent downloads.
- Effective worst-case in-flight upload requests =
  `--transfers × --filen-upload-concurrency` = 8 × 16 = **128** for large files.
  Nothing throttles that: the backend pacer has no TPS limit (only retry
  backoff), and `--tpslimit` is the only global cap.
- `--vfs-write-back` is a *data-loss window*, not a throughput knob: 1h means
  dirty files sit in `/var/cache/rclone` for an hour before any upload; 30s
  starts the upload almost immediately after the last close.

## `--tpslimit` is global, but on this deployment it never bound

`--tpslimit N` installs one process-wide token bucket in the HTTP transport
(`fs/fshttp/http.go:627`) — one token per HTTP request, for **every** backend and
**every** Filen call: chunk GET, chunk POST, `/v3/dir/content`, `/v3/upload/done`.
The Filen SDK uses rclone's HTTP client factory
(`filen/client/client.go:39`), so nothing escapes it.

`--tpslimit=16 --tpslimit-burst=32` therefore *permits* 16 requests/s after a
burst of 32, i.e. it is a ceiling of ≈16 MiB/s for bulk data and ~16 metadata
ops/s. It is a ceiling, not a rate: **it only binds if the mount can issue
requests faster than one every 62.5 ms.**

Measured on `mrpotatohead` against Filen (2026-11-19): one `/v3/…` API call
costs **~190-215 ms of server-side work**. That is not the network: `curl` to
the same host gives `connect=79 ms`, `tls=122 ms`, `ttfb=136 ms`, i.e. RTT ~40 ms
and a plain GET answered in ~14 ms. A sequential single-file read issues one
chunk GET at a time, so it runs at ~4 req/s; a cold small-file open costs ~7
path lookups plus a GET and takes ~1.65 s. At that per-call cost the bucket is
never reached — removing `--tpslimit` changed nothing measurable (see
[the synthesis](../syntheses/filen-mount-tuning-change.md#measured-2026-11-19)).

Where it *would* bind is concurrency, not size: `--transfers=8` uploads or a
Nextcloud scan issuing many opens at once can exceed 16/s and get spaced out.
So the correct reading is "not a bottleneck for reads, a possible brake on
parallel writes" — not "the hard cap".

Consequence for tuning: on this deployment the dominant cost is **request
count × per-request latency**, so the levers that matter are the ones that
remove round trips (path depth via `dir-cache-time`, lookups via
`attr-timeout`), not bandwidth or rate limits.

## Metadata caching levers

- `--dir-cache-time` (5m → 1h): fewer `POST /v3/dir/content` per directory. With
  a path-depth cost per lookup, this matters for tree walks and for Nextcloud
  stat storms. Cost: Filen has **no ChangeNotify**, so anything changed outside
  the mount is invisible for the whole window (mount docs say exactly this).
  Changes made through the mount invalidate immediately.
- `--attr-timeout` (1s → 30s): fewer kernel→rclone `Getattr` calls (each a
  depth-priced `FindFile`), at the cost of the documented truncation/garbage
  window if a remote file changes length inside it. Safe only when all writers
  go through the mount.
- `--vfs-fast-fingerprint`: on Filen the hash comes **free** with the listing
  metadata (`filen.go:238-240`; `Hash()` only re-fetches when empty), so dropping
  the hash from fingerprints buys almost nothing and loses accuracy. For this
  backend it is at best neutral, arguably counterproductive.

## What is a no-op or near no-op here

| Flag | Verdict for Filen |
|---|---|
| `--vfs-read-chunk-size`, `-limit` | request count unchanged (1 MiB wire chunks); only window bookkeeping |
| `--multi-thread-chunk-size` | ignored; backend pins 1 MiB |
| `--checkers` | no effect on a mount at all (docs) |
| `--vfs-links` | symlink translation only; zero request impact |
| `--transfers` for reads | no effect (writeback only) |
| `--tpslimit` | global; removing it only lifts the self-imposed cap |
