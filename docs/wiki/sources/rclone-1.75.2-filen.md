# Source: rclone 1.75.2 — Filen backend internals

Code-level provenance for the `filen` backend as shipped by the nixpkgs pin in
this repo. Read 2026-11-18. **Version-sensitive**: everything here is
rclone **v1.75.2** + `filen-sdk-go` **v0.0.39**; later releases change details
(see *Version notes*).

## Provenance

| Item | Value |
|---|---|
| Repo pin | `flake.lock` → `nixpkgs` rev `ac6b2166e7a9375683b8e98f860f273222337b16` |
| Package | `/nix/store/p4x1zk537d2lndx91ca289nm0q4fpd14-rclone-1.75.2` (`bin/rclone`) |
| `rclone version` | `v1.75.2` (host also has it in `/run/current-system/sw/bin/rclone`) |
| Verified with | `nix eval --raw --impure --offline --expr '…inputs.nixpkgs.legacyPackages.x86_64-linux.rclone.version'` → `1.75.2` |
| Backend present | yes — `rclone help backend filen` lists Standard + Advanced options |
| Backend introduced | v1.73.0 (`docs/content/filen.md`: `versionIntroduced: "1.73"`; changelog v1.73.0 "New backends … Filen (Enduriel)") |
| Go module dep | `github.com/FilenCloudDienste/filen-sdk-go v0.0.39` (`go.mod`) |
| Code read | <https://github.com/rclone/rclone/tree/v1.75.2/backend/filen> (`filen.go`, 1212 lines), SDK tag `v0.0.39` |
| Docs | <https://rclone.org/filen/> (page last updated 2026-05-01; content identical to `docs/content/filen.md` at v1.75.2) |

Filen-specific options at 1.75.2 (`rclone help backend filen`): `--filen-email`,
`--filen-password`, `--filen-api-key` (all required; password/api-key must be
`rclone obscure`d), `--filen-upload-concurrency` (int, **default 16**),
`--filen-encoding`, plus internal-only `master_keys`, `private_key`,
`public_key`, `auth_version`, `base_folder_uuid`, `description`. There are **no
filen-specific rate-limit, chunk-size or timeout flags**.

## Request accounting (per operation)

| Operation | HTTP requests | Where |
|---|---|---|
| Resolve any path | **1 POST `/v3/dir/content` per path segment** (`FindItem` walks from the account root, decrypts each level) | SDK `filen/cloud.go:27-60` |
| `List(dir)` (fs.List) | path-depth POSTs (`FindDirectory`) + 1 `POST /v3/dir/content` | `backend/filen/filen.go:257`; SDK `cloud.go:137` |
| Upload, 1 MiB chunk | 1 `POST /v3/upload?uuid&index&parent&uploadKey&hash` (chunk body is client-side AES-encrypted, SHA-512 of ciphertext in query) | `filen.go:437` → SDK `upload.go:46`; `client/v3_upload.go` |
| Upload finish | +1 `POST /v3/upload/done` (empty file: `/v3/upload/empty`) | SDK `upload.go:143`; `client/v3_upload_done.go` |
| Upload post-steps | +2 POSTs in parallel: parent/share update and search-index add | SDK `upload.go:213-218`; `cloud.go:626` |
| Upload pre-step | +path-depth POSTs (`FindDirectoryOrCreate` re-walks every segment on **every** upload) | `filen.go:334`; SDK `cloud.go:103` |
| Download, 1 MiB chunk | 1 `GET https://egest.filen-*.net/<region>/<bucket>/<uuid>/<chunk>` | SDK `download.go:269` `fetchAndDecryptChunk` |
| Move / rename | server-side (`/v3/file/move`, `/v3/dir/move`), with extra metadata calls on shared items | `filen.go:831-1035` |

So a 1 GiB upload ≈ **1024 chunk POSTs + 1 done + 2 metadata + (depth) dir
POSTs**; a 1 GiB download ≈ **1024 GETs**.

### Chunk size: 1 MiB, always

`ChunkSize = 1024 * 1024` (`filen/consts.go`), documented upstream: "The binary
data of files is saved in chunks of 1MiB"
(<https://docs.filen.io/docs/api/guides/files>). rclone's own chunker is **not**
used for Filen: the backend implements `fs.ChunkWriter` at 1 MiB granularity and
rejects non-multiples (`filen.go:501`, error "chunk size must be a multiple of
1MB"). rclone's `--multi-thread-chunk-size` therefore does not apply; only the
1 MiB wire size does.

### Upload paths (two of them)

1. `Object.Update` / `Fs.Put` → SDK `UploadFile` → **sequential** 1 MiB POSTs
   (`filen.go:752`, `325`; SDK `upload.go:207` loop).
2. `Fs.OpenChunkWriter` → `chunkWriter` with `Concurrency: f.concurrency`
   (= `--filen-upload-concurrency`, default 16) (`filen.go:489-530`). This path
   is used only by rclone's **multi-thread copy**, which VFS writeback reaches
   through `operations.Copy` (`vfs/vfscache/item.go:655` → `fs/operations/copy.go:268`)
   when the source file is ≥ `--multi-thread-cutoff` (default 256Mi) and
   `--multi-thread-streams` > 1 (default 4). Backend concurrency overrides the
   flag (`fs/operations/multithread.go:183-185`): **16 concurrent 1 MiB chunks
   per large file**.

### Download path: sequential 1 MiB GETs, per file

`Object.Open` parses `RangeOption`/`SeekOption` and returns
`GetDownloadReaderWithOffset(ctx, file, offset, limit)` (`filen.go:729-744`).
SDK `ChunkedReader.Read` fetches **one chunk at a time** as the caller reads
(`download.go:352-380`), no prefetch, no intra-file parallelism, and verifies the
BLAKE3 hash at `Close` when the whole file was read.

> CONTRADICTION: the SDK's own doc comment on `ChunkedReader` claims it downloads
> "chunks in parallel" (`filen/download.go`, type comment). The implementation is
> strictly sequential: a single `fetchAndDecryptChunk` call per loop iteration.
> Code treated as authoritative.

Consequence (inference, code-derived): per-file download throughput ≈
`1 MiB / RTT` — a hard latency ceiling that no rclone flag raises except
`--vfs-read-chunk-streams` (rclone opens N parallel range readers, each of which
becomes its own sequential 1 MiB stream; `fs/chunkedreader/parallel.go:76`).

### Pacer, tpslimit, retries

- The backend has one pacer: `fs.NewPacer(ctx, pacer.NewDefault(MinSleep 10ms,
  MaxSleep 2s, DecayConstant 2))` (`filen.go:166`, defaults "copied from box").
- `pacer.Call` wraps **only** the multi-thread upload chunk POST (`filen.go:437`)
  — not `Put`'s chunks (SDK-internal), not downloads, not listings.
- At 1.75.2 `fs.NewPacer` does **not** take the TPS limit; `--tpslimit` is a
  process-global HTTP token bucket applied in the transport:
  `accounting.LimitTPS` in `fs/fshttp/http.go:627`, started in
  `fs/accounting/accounting.go:42`. The Filen SDK builds its client with
  `fshttp.NewClientCustom` (`filen/client/client.go:39`), so **every Filen HTTP
  request — chunk GET, chunk POST, dir content, upload/done — consumes a
  `--tpslimit` token**. `--tpslimit 16` therefore capped the whole mount at
  16 requests/s ⇒ ≈16 MiB/s aggregate for bulk transfer, and ~16 small-file
  operations/s.
- Retries: the SDK inspects only the JSON envelope (`status`/`message`), never
  the HTTP status code (`client/client.go:160-200`), and has no retry loop. A
  429/5xx is surfaced as a generic error; `fserrors.ShouldRetry` in 1.75.2 keys
  off connection-level strings/sentinels only (`fs/fserrors/error.go:381-399`,
  no "429" entry). There is **no status-aware backoff** on the Filen path.

### Capabilities

| Capability | Status |
|---|---|
| Hashes | BLAKE3 only (`filen.go:238-240`); the value comes from listing metadata, `Hash()` only re-fetches when empty |
| Server-side Move / DirMove | yes (`filen.go:831`, `982`) |
| Server-side Copy | **no** `Copy` method on `Fs` ⇒ copy = download + upload |
| `CanHaveEmptyDirectories` | true (`filen.go:169-174`) |
| ChangeNotify / polling | **absent** ⇒ external changes only appear when `--dir-cache-time` expires |
| ModTime | files: full; directories: creation time only (`rclone.org/filen`) |
| Empty files | supported via `/v3/upload/empty` |

## Version notes (2026-11-18)

- `v1.76.0` was released **2026-11-06** (changelog). Filen delta there is only
  "Fix incorrect modtime after updating a file or setting its modtime", so the
  request/throughput model above still holds for 1.76.
- Upstream is still churning the SDK: issue #10337 "filen: update filen-sdk-go to
  v0.0.41" open 2026-11-13; #10282 (multi-thread uploads missing parent share
  links) fixed 2026-11-07; #9289 made upload chunks individually retryable
  (v1.74.0). Throughput numbers in this page must be re-checked after any bump.
- Open upstream: **#9130 "Crypt + Filen = very slow"** (2026-01-31, still open).
