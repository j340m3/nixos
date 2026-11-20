# Source: Filen service — API shape, limits, community reports

What the Filen *service* (not rclone) imposes on uploads/downloads, from Filen's
own docs and from field reports. Compiled 2026-11-18.

## Provenance

| Item | Value |
|---|---|
| API guide | <https://docs.filen.io/docs/api/guides/files> (transferred files: "Files and directories") |
| API overview | <https://docs.filen.io/docs/api/specs> (hosts, response envelope) |
| CLI docs | <https://docs.filen.io/docs/cli-rs/usage>, `/docs/cli-rs/managed-rclone` |
| Rate-limit profile | <https://apis.io/rate-limits/filen/filen-rate-limits> (dated 2026-10-28) |
| Upstream issue | <https://github.com/rclone/rclone/issues/9130> (open) |
| Forum | <https://forum.rclone.org/t/53810>, <https://forum.rclone.org/t/53381>, <https://forum.rclone.org/t/53043> |

## Service model (documented)

- **Chunk size is fixed at 1 MiB** = 1 048 576 bytes, both directions. Upload:
  one authenticated `POST /v3/upload` per chunk with `uuid`, `index`, `parent`,
  `uploadKey`, `hash` (SHA-512 of the *encrypted* chunk); finish with
  `POST /v3/upload/done`. Download: one authenticated `GET
  https://<host>/<region>/<bucket>/<uuid>/<chunk>` per chunk, concatenate.
  `ingest.filen.io` = uploads, `egest.filen.io` = downloads. This is a
  per-chunk-request protocol by design, not an artefact of rclone.
- **Paths are UUIDs**: every path lookup is a traversal from the root, one
  directory-content call per segment — there is no "stat by path" endpoint.
  Directory listing = `POST /v3/dir/content`.
- **Encryption is client-side** (master key + per-file key), so the server can
  never dedupe, hash-check or server-side copy user data cheaply; rclone
  supports BLAKE3 hashes and server-side move only.
- **Empty files**: the API guide says "it is not possible to upload empty files
  to Filen" (chunked path). The SDK nevertheless posts `/v3/upload/empty`, so in
  practice rclone can create zero-byte files.

## Rate limiting: no published numbers

- Filen **publishes no API rate limits**; the APIs.io rate-limit profile
  (retrieved 2026-10-28) records exactly that absence ("The provider publishes
  no rate limits that could be read"). There is no Filen docs page for 429s,
  quotas, or per-account concurrency.
- Filen's own client is built to be polite and configurable, which implies the
  limit exists but is not contractual: the CLI exposes `--concurrency` ("Limit
  concurrent API connections"), `--requests-per-sec` ("Maximum number of API
  requests per second"), `--upload-bandwidth-kbps`, `--download-bandwidth-kbps`
  and `--memory-budget-bytes` (<https://docs.filen.io/docs/cli-rs/usage>).
- Filen's CLI docs recommend exporting the auth config to avoid a login request
  per session "if you're experiencing rate-limiting, e.g. in clustered WebDAV or
  S3 servers" (search-indexed snippet of <https://docs.cli.filen.io>; the page is
  a JS app and could not be rendered for direct verification — treat as
  secondary evidence).
- The API has a `/user/lock` endpoint ("acquire a lock for a resource, which
  lasts 60 seconds"), used by Filen's own clients for multi-writer coordination —
  not used by rclone's backend.
- **429 consequence in rclone 1.75.2 is not graceful**: the Filen SDK never
  inspects the HTTP status (it parses the JSON envelope only) and has no retry,
  and `fserrors.ShouldRetry` has no `429` entry. A throttled chunk GET/POST
  therefore surfaces as a hard error for that file; only the multi-thread upload
  path retries (rclone pacer, `filen.go:437`). See
  [rclone-1.75.2-filen](rclone-1.75.2-filen.md).

## Field reports (throughput, throttling, bans)

- **Crypt + Filen upload ≈ 3 MiB/s** while native Filen goes ~100 MiB/s:
  issue #9130 (2026-01-31, still open) and forum #53810 (2026-05-18). Cause is
  architectural, not throttling: crypt feeds one sequential stream into the
  backend's `Put` path (1 MiB POST per RTT), whereas native Filen uploads of
  files ≥256 MiB go through `OpenChunkWriter` with 16 parallel 1 MiB chunks.
  Both reporters "fixed" it by pre-encrypting to local disk first.
- **No account bans or 429 storms reported** in the rclone forum/issues corpus
  searched (2026-11-18). The recurring Filen failures are auth (`getMasterKeys`),
  DNS (Quad9 returns NXDOMAIN for `gateway.filen-6.net`, forum #53381), and the
  crypt slowness above — not rate limiting.
- Filen support's position on rclone is that the integration is maintained
  upstream by rclone, with Filen supplying the SDK (forum #53043).
- Backpressure evidence internal to the SDK: `MaxSmallCallers = 64` caps
  concurrent small API goroutines inside one process
  (`filen/consts.go`), i.e. the SDK itself assumes dozens, not hundreds, of
  in-flight small requests.

> CONTRADICTION: Filen's API guide states empty files cannot be uploaded, while
> `filen-sdk-go` v0.0.39 exposes `POST /v3/upload/empty` and rclone uses it. Code
> wins; the doc statement describes the chunked-upload path only.

## Managed rclone (what Filen itself ships)

`filen mount` runs a managed rclone and exposes only `--cache-size` and
`--transfers`, plus passthrough `[RCLONE_ARGS]`
(<https://docs.filen.io/docs/cli-rs/managed-rclone>). No Filen-recommended
`--vfs-*` tuning exists, so there is **no upstream-endorsed mount tuning** for
this backend.
