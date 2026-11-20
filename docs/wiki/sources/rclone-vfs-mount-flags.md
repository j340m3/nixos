# Source: rclone 1.75.2 — mount/VFS flag defaults and semantics

Defaults and behaviour of the flags in the Filen mount option set, from the
shipped binary (`rclone 1.75.2`, `rclone mount --help` / `rclone help flags`),
the upstream docs, and the v1.75.2 source tree. **Version-sensitive to 1.75.2.**

## Provenance

| Item | Value |
|---|---|
| Binary | `/nix/store/p4x1zk537d2lndx91ca289nm0q4fpd14-rclone-1.75.2/bin/rclone` |
| Docs | <https://rclone.org/commands/rclone_mount/>, <https://rclone.org/docs/>, <https://rclone.org/flags/> |
| Source | <https://github.com/rclone/rclone/tree/v1.75.2> (`vfs/`, `cmd/mountlib/`, `fs/`) |

## Defaults

| Flag | Default (1.75.2) | Verified via |
|---|---|---|
| `--buffer-size` | **16Mi** | `rclone help flags`; `docs/content/docs.md:1039` |
| `--transfers` | **4** | `rclone help flags` |
| `--checkers` | 8 (no effect on VFS — mount docs state so) | `rclone_mount.md` "VFS Performance" |
| `--vfs-write-back` | **5s** | `rclone mount --help`; `rclone_mount.md` |
| `--dir-cache-time` | **5m0s** | `rclone mount --help`; `rclone_mount.md:596` |
| `--attr-timeout` | **1s** | `rclone mount --help`; `rclone_mount.md:447-467` |
| `--tpslimit` / `--tpslimit-burst` | **0 (off)** / **1** | `rclone help flags`; `docs.md:2727` |
| `--vfs-cache-max-age` | **1h** | `rclone mount --help` |
| `--vfs-cache-max-size` / `--vfs-cache-min-free-space` | off / off | `rclone mount --help` |
| `--vfs-cache-poll-interval` | 1m | `rclone mount --help` |
| `--vfs-read-chunk-size` / `-limit` | **128M** / off | `rclone mount --help` ("VFS Chunked Reading") |
| `--vfs-read-chunk-streams` | **0** (sequential; Go zero value, no explicit default) | `vfs/vfscommon/options.go:202` |
| `--vfs-read-ahead` | off (extra read-ahead over `--buffer-size`) | `rclone mount --help` |
| `--vfs-fast-fingerprint` | false | flag default |
| `--vfs-links` | false | flag default; `rclone_mount.md` "Symlinks" |
| `--daemon-wait` | **1m0s** | `rclone mount --help` |
| `--multi-thread-cutoff` / `-streams` | 256Mi / 4 | `rclone help flags` |

## Semantics that matter here

- **`--buffer-size`**: "In memory buffer size when reading files for each
  `--transfer`"; with `mount`/`cmount` "each open file descriptor will use this
  much memory for buffering" (`docs.md:1041-1045`). Under `--vfs-cache-mode=full`
  it is also the downloader's read-ahead **window** in RAM
  (`vfs/vfscache/downloaders/downloaders.go:289` `window := ci.BufferSize`), on
  top of `--vfs-read-ahead` which is buffered on disk (`rclone_mount.md`
  "`--vfs-cache-mode full`"). Mount docs advise against large values in full mode.
- **`--transfers`** in a mount bounds **only concurrent write-back uploads**:
  `vfs/vfscache/writeback/writeback.go:441` (`if wb.uploads >=
  fs.GetConfig(ctx).Transfers` → "delaying writeback as --transfers exceeded").
  It does **not** bound concurrent opens, downloads, or reads. Docs:
  "When using VFS write caching … the global flag `--transfers` can be set to
  adjust the number of parallel uploads of modified files from the cache (the
  related global flag `--checkers` has no effect on the VFS)".
  Each writeback goes through `operations.Copy` (`vfs/vfscache/item.go:655`), so
  a single file ≥ `--multi-thread-cutoff` (256Mi) may itself use
  `--filen-upload-concurrency` (16) parallel 1 MiB chunk uploads.
- **`--vfs-write-back`**: "Time to writeback files after last use when using
  cache (default 5s)"; files are uploaded only when closed **and** not accessed
  for this long. Unuploaded files are recovered on next start with the same flags.
- **`--dir-cache-time`**: how long a directory is considered up to date. Changes
  made *through* the VFS appear immediately; changes made elsewhere appear only
  after expiry unless the backend supports `--poll-interval` polling
  (`rclone_mount.md:590-605`). Filen has no `ChangeNotify` → no polling.
- **`--attr-timeout`**: kernel attribute (size/mtime) cache. Upstream explicitly
  documents a corruption window: "You may see corruption if the remote file
  changes length during this window … The higher you set `--attr-timeout` the
  more likely it is" (`rclone_mount.md:462-470`). It is a FUSE `attr_timeout`,
  applied before rclone is even consulted.
- **`--vfs-fast-fingerprint`**: fingerprints use size+mtime only, dropping the
  hash when the backend's hash is slow. Per `rclone_mount.md` "Fingerprinting",
  the flag exists for backends where hashing costs an extra call (local, sftp)
  or extra work; it makes fingerprints less accurate and can invalidate cached
  entries when toggled.
- **`--vfs-links`**: symlink translation via `.rclonelink` files, VFS-scoped
  (vs global `--links`). No effect on request counts.
- **`--vfs-cache-min-free-space`**: eviction target on the cache filesystem;
  only enforced every `--vfs-cache-poll-interval` and never for open files, so
  it can be overshot (`rclone_mount.md` cache notes).
- **`--daemon-wait`**: on Linux the **maximum** time the parent waits for the
  mount to become ready; with `0` the readiness wait is skipped entirely
  (`cmd/mountlib/mount.go:346-350` — `if err == nil && Opt.DaemonWait > 0`), so
  `systemd`/automount consumers can race the mount.
- **`--tpslimit`**: process-global HTTP token bucket, one token per HTTP request,
  applied in the transport (`fs/fshttp/http.go:627`, started at
  `fs/accounting/accounting.go:42`), not per backend and not per pacer. Docs:
  "A transaction is roughly defined as an API call … For HTTP based backends it
  is an HTTP PUT/GET/POST/etc and its response" (`docs.md:2727-2751`).
- **`--vfs-read-chunk-size` under `--vfs-cache-mode=full`**: still used — the
  cache downloader wraps `chunkedreader` with these values
  (`vfs/vfscache/downloaders/downloaders.go:549`). Chunks are *not* buffered in
  memory; `--vfs-read-chunk-size-limit` caps the doubling.

## `args2env` is not an rclone flag

`args2env` is handled by the **mount helper** (`fs/mount_helper.go:122`), i.e. it
is valid in an `/etc/fstab` / `fileSystems.<name>.options` (`-o …`) list, where
`mount.rclone` translates options into environment for the daemon. It does not
appear in `rclone mount --help`, so passing it as a literal CLI flag
(`rclone mount --args2env …`) would be rejected as an unknown flag. This repo's
mounts are fstab-style (`flake.lib.rcloneMount` → `fileSystems.*.options`), so
the option is correct there.
