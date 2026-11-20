# Filen mount tuning change (2026-11-18) — verdict

Decision-grade answer to: *"what do the toggled mount options actually do for
the Filen backend, and what should the performance impact be?"*

Applies to `/mnt/filen/services/nextcloud` (`modules/services/nextcloud.nix`),
changed in commit `c54af97` "Performance tweaking on the filen backend."
(2026-11-18). rclone **1.75.2** (nixpkgs rev `ac6b2166…`), filen-sdk-go
**v0.0.39**. Evidence:
[rclone-1.75.2-filen](../sources/rclone-1.75.2-filen.md) ·
[rclone-vfs-mount-flags](../sources/rclone-vfs-mount-flags.md) ·
[filen-service](../sources/filen-service.md) ·
[request mechanics](../concepts/rclone-filen-mount-tuning.md).

## Bottom line

The change is **safe, simpler, and slightly more durable — but no throughput
claim survives measurement.** Two predictions died, and they are worth more than
the flags:

1. **`--tpslimit=16` was never a bottleneck.** Measured on `mrpotatohead`: a
   Filen `/v3/…` call costs **~190-215 ms**, so a sequential mount issues ~4
   requests/s and never reaches a 16/s bucket (which permits one every 62.5 ms).
   `curl` to the same endpoint gives RTT ~40 ms and TTFB 136 ms, so the cost is
   server-side, not this VPS's uplink. Removing the cap changed nothing.
2. **The `-13%` deep-metadata "win" cannot exist.** `dir-cache-time` and
   `attr-timeout` change how long an answer is reused; the benchmark lists each
   directory once in a fresh process, which no value of either flag can affect.
   The measured spread was noise, and a later run measured the noise floor
   directly (~1.6x) by comparing two profiles that differ only in
   `--buffer-size`.

What is actually established:

- **No reproducible regression in any phase**, over 7 passes and 3 profiles.
- **Durability improved** by construction: `vfs-write-back` 1h → 30s shrinks the
  window in which acknowledged writes exist only in the local cache.
- **Cache growth is now bounded** per mount (`vfs-cache-max-size`), instead of
  relying on `min-free-space` alone — that is the change most likely to prevent
  an outage on the 60 GB VPS.
- The one repeating delta, `small-write-local` favouring the new profile 7/7,
  has **no established mechanism**, so it is not the reason to keep anything.

**Outcome: kept and rolled out to every Filen mount as a shared helper profile
with a per-mount override layer** — on safety, durability and explicit cache
bounds, not on a speed win. See *Rollout* below.

## Measured (2026-11-19, `mrpotatohead` → Filen)

`scripts/rclone-bench.sh --seed --seed-layout deep --repeat 3 --write`, medians
of 3 passes with the page cache dropped before each profile and the profile
order alternated per pass:

| phase | old | new | can the flag diff move this phase at all? |
|---|---|---|---|
| `metadata-listing-cold` | 287 ms | 272 ms | no — one readdir of a flat dir, cold |
| `metadata-listing-warm` | 54 ms | 61 ms | no |
| `metadata-deep-cold` | 30190 ms | 26165 ms | **no** — each of the 20 dirs is listed once, so `dir-cache-time` cannot bind |
| `metadata-deep-warm` | 345 ms | 286 ms | no |
| `small-read-cold` | 33195 ms | 33013 ms | only via `tpslimit`, which never binds (see below) |
| `small-read-warm` | 902 ms | 791 ms | no |
| `small-read-warm2` | 342 ms | 860 ms | only via `--buffer-size`, weakly |
| `big-read` (64 MiB) | 4402 ms | 6961 ms | only via `tpslimit` and chunk size, both no-ops here |
| `small-write-local` | 8770 ms | 6856 ms | no clean mechanism; repeats 7/7 |
| `small-write-flush` | 358 ms | 294 ms | **does not measure uploads** — see below |

The last column is the point: most of these phases **cannot** respond to the
flags under test. `dir-cache-time` and `attr-timeout` change how long an answer
is *reused*; a phase that asks each question once sees no difference. `tpslimit`
cannot bind when a request takes ~200 ms. `--buffer-size` does not change any
request count. So the honest reading of this table is that it is a background
noise measurement with a handful of unresponsive phases, not a per-flag result.

**Retracted: the "-13% deep metadata win".** An earlier draft of this page
called `metadata-deep-cold` the one confirmed benefit. It cannot be: both
profiles cache a directory for at least 5 minutes and the phase lists each
directory exactly once. The 3-pass result was treated as order-independent
because `new` won the pass where it ran first — but a per-pass win inside ±1.5x
noise is not evidence of a mechanism that does not exist. The flag that would
actually show here, `dir-cache-time`, needs a *repeated* listing (a long-lived
mount, or a second walk in the same process) and this harness never does one.

`small-write-flush` is not an upload measurement, and that is a harness bug. It
times the unmount, and 200 dirty files with `--transfers 1` cannot upload in the
166-443 ms it reports: at the ~40 ms RTT measured below, the old profile would
need ≥8 s just in round trips. The unmount is aborting pending writeback rather
than awaiting it. Until the new `lsf` count check in `rclone-bench.sh` confirms
otherwise, treat `small-write-flush` as "teardown time" and treat every claim
about `--transfers` / `--vfs-write-back` throughput as **unmeasured** (the
durability argument for the 30 s value is semantic, not timings).

What survives from these numbers: `small-write-local` favours the new profile in
**7 of 7** paired passes across both runs (median ratio 0.76-0.78), the only
delta that repeats. Its mechanism is not established — the differing flags
should not affect writing into the local cache — so it is a reason not to worry
about the change, not a reason to keep it.

Derived constants, which matter more than any flag:

- **one Filen API call ≈ 190-215 ms**, in both profiles and both phases.
- a **cold open of a 32 KiB file ≈ 1.65 s** (≈7 path segments for
  `dir/content` + 1 chunk GET).
- a **deep directory listing (7 segments) ≈ 1.4 s**.
- 64 MiB read: 3.9-7.8 s *depending on the moment*, i.e. 8-17 MB/s.

**Calibration (curl from `mrpotatohead`, 2026-11-19):** `connect=79 ms`,
`tls=122 ms`, `ttfb=136 ms` to `https://gateway.filen.io/`. Network RTT is
therefore ~40 ms and a plain GET is answered ~14 ms after the handshake. The
190-215 ms per API call is **Filen's server-side work on the `/v3/…` endpoints**
(a `dir/content` search costs far more than `/`), not this VPS's uplink.
Request *count* is the only lever left; a faster connection would change
nothing.

So cost is `requests x ~200 ms`. Nothing about bandwidth or rate limits is the
constraint; round trips are. `--tpslimit=16` permits 62.5 ms spacing, three times
faster than a request actually completes.

`big-read` (64 MiB) is a control, not a measurement. Neither profile changes how
many 1 MiB GETs a sequential read issues (Filen pins the chunk size; the removed
`vfs-read-chunk-size` only changes what rclone asks per `Open`), and the bucket
that `tpslimit` allowed could add at most `max(0, (chunks-32)/16)` seconds — 2 s
on 64 MiB. The two runs then disagreed in both directions: the first had `old`
faster (4402 vs 6961 ms), the second had `new` faster in 4/4 passes (e.g. 2922 vs
4247 ms) while `old` threw a 34101 ms outlier. **Large sequential reads are not
measurable with this harness**, and the 1.8x "win" from the earliest single
`old`-first run stays retracted.

### Second run (4 passes, `old,new,new16`)

`--repeat 4 --profiles old,new,new16`, which lets `old` and `new16` each run
first twice and last twice. `new` ran in the middle slot every time, so its
medians are the least trustworthy column. The run drifts badly too: passes 3-4
are uniformly faster than 1-2 (Filen-side, not config), so a median across four
passes mixes the profile with when it happened to run.

The run's value is as a **noise calibration**, and it is decisive:

- `new` and `new16` differ *only* in `--buffer-size`, which cannot affect a
  directory listing — yet `metadata-deep-cold` differs by 1.6x between them in a
  single pass (27514 vs 16802 ms). That is the noise floor, measured in situ.
- `new16` beat `old` on that phase in 4/4 passes (ratios 0.95, 0.97, 0.54,
  0.65), which would have been reported as a real 19-46% win — and it is
  impossible, because neither profile does anything a cold readdir can observe.

So treat any per-phase delta below ~50% in either run as uninterpretable, and
read the phases through the "can the diff move this?" column above rather than
by comparing numbers.

Paired counts on the balanced pair (`new16` vs `old`): `metadata-deep-cold` 4/4,
`small-read-cold` 3/4, `small-write-local` 3/4, `big-read` 2/4. On `new` vs
`old`: `small-write-local` 4/4, `small-read-cold` 3/4, `metadata-deep-cold` 2/4,
`big-read` 4/4.

The buffer question is therefore still open and, on the evidence, not worth
more runs: `warm2` favours 16M (6/7 paired across both runs) while
`small-write-local` and `big-read` favour 8M in this run. Keep `buffer_size=8M`
on the 2 GB nextcloud VPS for the memory reason it was chosen for — 8 MiB ×
concurrent preview handles is the real argument, and the performance delta is
inside the noise floor either way. If this is ever revisited, measure **request
counts** (e.g. `POST /v3/dir/content` per workload), not wall clock: at ~200 ms
per call the count is deterministic and the clock is not.

## Per-flag verdict

| Change | Default (1.75.2) | What it does for Filen | Verdict | Evidence |
|---|---|---|---|---|
| `tpslimit=16`/`burst=32` → **removed** | 0 (off) / 1 | Global HTTP token bucket (`fshttp/http.go:627`), one token per request. Permits 16/s; **a request takes ~200 ms here**, so a sequential mount runs at ~4/s and never reaches it | **Neutral in practice** (measured); a possible brake on high-concurrency writes only | **Strong** (measured; retracts the original prediction) |
| `transfers=1` → **8** | 4 | Only bounds concurrent writeback uploads (`vfscache/writeback/writeback.go:441`). 8 files upload in parallel instead of queueing | **Helps** bulk writeback | **Weak here** — `small-write-flush` never timed the uploads |
| `vfs-write-back=1h` → **30s** | 5s | Idle time after close before a dirty cache file is uploaded. Shrinks the unuploaded-data window from 1h to 30s | **Helps** durability; perf-neutral | **Strong** (docs + semantics) |
| `dir-cache-time` 5m → **1h** | 5m | Fewer `POST /v3/dir/content`; path lookups cost 1 POST *per segment*, so this compounds. Within one process both values cache the same paths, so the 1h value mostly helps across restarts | **Helps** metadata; cost = 1h staleness for out-of-band changes (Filen has no ChangeNotify) | **Strong** on mechanism; **unmeasured** (a cold listing cannot see it) |
| `attr-timeout` **added 30s** | 1s | Fewer kernel→rclone `Getattr`s (each a depth-priced `FindFile`). Upstream documents a truncation/garbage window when a remote file changes length inside the timeout | **Small help**, **real but bounded risk** | **Medium** (docs are explicit about the risk; magnitude unmeasured) |
| `buffer_size=8M` **added** (default 16Mi) | 16Mi | Per-open-file RAM read window (`downloaders.go:289`). Halves memory per open file. Also the transfer buffer for uploads | **Neutral on speed, halves memory**; the `new16` run did not separate it from noise | **Weak** — keep for RAM on the 2 GB VPS |
| `vfs-read-chunk-size=32M` + `-limit=1G` → **removed** (128M / off) | 128M / off | Filen always transfers 1 MiB per HTTP request; chunk size only changes how many bytes rclone requests per `Open` | **Neutral** (no request-count change) | **Strong** (SDK pins 1 MiB; backend rejects other sizes) |

Not part of the change but worth knowing: `args2env` is a **mount-helper**
option (`fs/mount_helper.go:122`), valid in `fileSystems.*.options` (as used
here) and invalid as a literal `rclone mount` CLI flag; `daemon-wait=0` skips
the mount-readiness wait entirely (`cmd/mountlib/mount.go:346`), so consumers
must probe (the existing `…-tmpfiles-resetup` unit already does);
`vfs-fast-fingerprint` buys almost nothing on Filen because the BLAKE3 hash is
already in the listing metadata.

## Filen-side limits (what actually constrains the mount)

- **1 MiB per HTTP request, both directions**, fixed by the service design
  (<https://docs.filen.io/docs/api/guides/files>) and hard-coded in the SDK
  (`ChunkSize = 1024*1024`). Downloads are **sequential within a file** — the
  SDK comment claiming parallel chunk downloads is wrong.
- **Path operations are per-segment**: one `POST /v3/dir/content` per path
  component. Deep trees are metadata-expensive.
- **No published rate limits**; no documented 429 semantics; no Filen-recommended
  mount tuning. Filen's own CLI exposes `--requests-per-sec`/`--concurrency`,
  implying throttling exists but is unquantified.
- **429s are not handled gracefully** at 1.75.2: the SDK ignores HTTP status and
  does not retry; only the multi-thread upload chunk path retries.
- **Realistic throughput**: native Filen uploads of large files reach ~100 MiB/s
  (16 parallel chunks); single-stream paths (crypt, or `Put`) collapse to
  ~3 MiB/s on a home uplink (issue #9130, forum #53810).

## Rollout (decided 2026-11-18, implemented)

Scope: **Filen mounts only**, now. The SFTP-to-NAS mounts keep their settings
except the one bounded experiment below; they get a separate pass.

Profiles live in `modules/nix/lib/rclone-mount.nix` so the values have exactly
one home:

- `profile = "filen-service"` — `dir-cache-time=1h`, `attr-timeout=30s`,
  `vfs-write-back=30s`, `vfs-cache-max-age=24h`,
  `vfs-cache-min-free-space=2G`, `transfers=8`. No `tpslimit`, no
  read-chunk overrides. For mounts whose data is written only through the mount.
- `profile = "filen-user"` — `attr-timeout=5s`, `vfs-cache-min-free-space=2G`,
  `transfers=8`, default 5m `dir-cache-time`. For personal mounts that other
  clients also write to, where an hour of invisibility would be a bug.

The helper also grew `cacheMode ? "full"`, because a second `vfs-cache-mode`
entry in `options` would silently depend on flag ordering.

Per-mount overrides kept *outside* the profile (they are about that consumer,
not about Filen):

| Mount | Override | Why |
|---|---|---|
| nextcloud (mrpotatohead) | `vfs-cache-max-size=8G`, `buffer_size=8M`, `filen-upload-concurrency=4` | 60 GB disk; RAM-poor 2 GB VPS, so 8 MiB read windows and a ≤64-request upload burst |
| postgres (mrpotatohead, woody) | `vfs-cache-max-size=4G`, `filen-upload-concurrency=8` | Dumps are the one large *sequential* write; 8 halves the 8×16=128 worst-case burst |
| jeromeb (rex) | `vfs-cache-max-size=2G` | Small VM |
| paperless (woody, SFTP) | `cacheMode = "writes"`, dropped `tpslimit=16` | Disk, not latency — see *SFTP cache mode* below |

Every Filen mount now also gets an explicit `vfs-cache-max-size`: with the
default of "unset" and `vfs-cache-min-free-space` as the only brake, the cache
grows until the disk is 2 G from full. That is the failure mode on a 60 GB VPS.

### SFTP cache mode (`writes` vs `full`) — a disk decision, not a latency one

The first rationale recorded here was wrong. In rclone 1.75.2 `--vfs-cache-mode
full` does **not** download a file before serving it: reads are streamed into a
**sparse** cache file and "if an application only reads the starts of each
file, then rclone will only buffer the start of the file" (upstream mount docs,
`--vfs-cache-mode full`). `full` is also documented as "otherwise identical to
`--vfs-cache-mode writes`". So time-to-first-byte is the same in both modes and
`writes` has no latency advantage.

The actual difference, and the actual reason paperless uses `writes`:

- `writes` — files opened **read-only** are read straight from the remote and
  never cached; write-only and read/write opens are cached and uploaded with
  retries.
- `full` — read-only opens are also cached, as sparse files.

Paperless on woody keeps its `dataDir` on this SFTP mount. Its PDFs are read
once for OCR, and the cache there has **no size cap** (`vfs-cache-max-size`
defaults to off) — only `vfs-cache-min-free-space=10G` from the SFTP block, plus
`vfs-cache-max-age=24h`. Re-OCRing or exporting the archive under `full` would
therefore duplicate it onto woody's root disk for a day. `writes` avoids that
copy and costs only re-fetching an already-read file, over a LAN.

`full` is the more compatible mode and would cache thumbnails for repeat views;
neither is a performance lever for paperless, whose source is on the LAN. If the
disk argument ever stops applying, `full` is the safer default and the helper
already supports it via `cacheMode`.

Note that the `tpslimit=16` removal on the SFTP mounts is **cosmetic**: the
bucket lives in the HTTP transport, and SFTP traffic does not go through it.

## Residual risks introduced by this change

1. **Write burst**: worst case in-flight chunks = `transfers × upload_concurrency`
   = 8 × 16 = **128** small POSTs for large files, unthrottled now that
   `tpslimit` is gone. The per-mount `filen-upload-concurrency` overrides above
   halve this where it matters (64 on nextcloud, 64 on postgres).
2. **Staleness**: 1h `dir-cache-time` + no ChangeNotify means anything written
   to Filen outside `filen-service` mounts is invisible for an hour. Cleared as
   safe: **every Filen mount is single-writer**, and the one mount with other
   clients (rex) keeps the 5m default.
3. **`attr-timeout=30s`**: documented FUSE truncation/garbage window if a remote
   file's length changes mid-window. Same single-writer argument covers it; do
   not raise further.
4. **429s fail the file**: see next section — the user assumption was wrong.

## Where a 429 actually bites

At 1.75.2 the SDK ignores HTTP status codes, so a 429 does not degrade — the
chunk `GET`/`POST` returns a short/garbage body or an error, rclone retries at a
coarser layer (or not at all on the download path), and the *file operation
fails*. So a burst does not cost "slower", it costs "a sync or a copy dies
mid-file".

Observed on this account (2026-11-19, during the seed upload): one
`POST /v3/search/add` failed with `http2: client connection force closed`,
attempt 1/3 failed, attempt 2/3 succeeded. `rclone copy` retried; the mount's
read path would not have.

Note what the measurement changed here: `--tpslimit=16` was never a working
governor for this deployment, because requests complete in ~200 ms and the
bucket allows one every 62.5 ms — it only ever mattered to concurrent
operations. So there is no "removed brake" story for reads. The burst bound
worth keeping is the per-mount `filen-upload-concurrency` cap; if Filen starts
answering 429s, lower that rather than restoring a blanket request rate.

## Verification

Benchmark harness: [`scripts/rclone-bench.sh`](../../../scripts/rclone-bench.sh)
— plan-by-default A/B of the pre-change flags against the new profile, using
extra read-only mounts of the same remote (`/mnt/rclone-bench/<profile>/data`),
separate cache dirs, a byte budget, and write tests confined to
`filen:services/rclone-bench`. It measures cold/warm directory listing, cold
open of small files, a large-file read, and N small writes. Nothing on the live
mounts is touched and no rebuild is needed, so the comparison is minutes apart
on the same hardware.

Two modes for the read corpus:

- `--sample-path` + `--sample-depth` reads **real data** (most faithful; the
  Nextcloud preview tree is `data/appdata_*/preview` with depth 3).
- `--seed` reads a **synthetic corpus** it uploads once to
  `filen:services/rclone-bench/corpus/<layout>` (300 × 32 KiB incompressible
  files + one 64 MiB file, distinct content per file so server-side dedupe
  cannot make one read cheaper than another). `--seed-layout deep` (default)
  puts each file under 4 nested dirs, so opening one pays the real 5-segment
  path cost; `flat` keeps them in one directory. Later runs reuse the corpus;
  `--seed-force` regenerates, `--seed-clean` purges. The corpus mount is
  `--read-only`.
- `--repeat N` runs every profile N times with the order alternated per pass
  and prints the per-phase median. Required for this backend: single-pass noise
  is ~2x, which is the same order as every effect being measured. The page
  cache is dropped before each profile unless `--no-drop-caches`.

Host findings from the first real runs (2026-11-19): root's PATH on
`mrpotatohead` has **no `fusermount`** (NixOS ships `fusermount3` under
`/run/wrappers/bin`), so the harness resolves an unmount command across
`fusermount3`/`fusermount`/wrapper paths and falls back to `umount`. An
absolute `--big-file` is refused: it names an object inside the remote.

Gate: benchmark on `mrpotatohead` first — **done, see Measured** — then
evaluate + deploy one host at a time (woody, then rex).

## Suggested next steps (ranked)

1. **Deploy** (`just check` + one host at a time). There is no measured
   regression across 7 passes, and the wins that matter (durability window,
   bounded cache) are structural. Waiting for a throughput number buys nothing,
   because this harness cannot produce one.
2. **Fix the write measurement before trusting any write claim**: confirm with
   the new `lsf` count check whether the unmount aborts writeback. If it does,
   time the upload after a `sync` (or with `--vfs-write-back 0`) instead of
   timing the unmount. Until then `transfers` and `vfs-write-back` are argued
   from semantics only.
3. **Do not spend more passes on `--buffer-size`.** The deltas are under the
   measured noise floor; the 8M value is a RAM decision for the 2 GB VPS. If a
   flag question ever needs settling, measure **request counts** (e.g.
   `POST /v3/dir/content` per workload), which are deterministic at ~200 ms per
   call, not wall clock.
4. **Reconsider what to measure next**: the only lever left is *removing
   requests*. `--vfs-read-chunk-streams 4` multiplies single-file read
   throughput; `attr-timeout` and `dir-cache-time` cut lookups but only help a
   long-lived mount re-reading the same paths. Bandwidth tuning is pointless on
   this backend.
5. **Watch for 429 / "Cannot unmarshal"** in the Filen logs; the rclone ≥1.76
   SDK bump (#10337) is the real fix for status handling.
6. **SFTP mounts**: separate pass. Dropping `tpslimit=16` there is cosmetic
   (the bucket is in the HTTP transport; SFTP bypasses it); the open question is
   `vfs-cache-min-free-space=10G` on a NAS that is being retired.
7. **Borg repo transport**: see
   [borg-backup-transport](../concepts/borg-backup-transport.md) — do not host
   borg repos on an rclone mount.
8. Re-benchmark after any rclone/SDK bump (1.76.0 is already out).
