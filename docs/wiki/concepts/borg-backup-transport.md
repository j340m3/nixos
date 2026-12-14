# Borg repository transport: never over a FUSE mount

Rule: **borg repos live on a filesystem whose `fsync` means something.** On this
fleet that means NFS or SMB from the NAS, or a local disk — not an `rclone` FUSE
mount.

## Why: rclone's FUSE `fsync` is a no-op that returns success

Verified in rclone 1.75.2 source:

- `cmd/mount/file.go:94` — `func (f *File) Fsync(ctx context.Context, req *fuse.FsyncRequest) (err error) { ... return nil }`
- `vfs/file.go:658` — `func (f *File) Sync() error { return nil }`

Both carry the comment *"we don't do anything except return OK"*. A
`vfs-cache-mode=full`/`writes` mount therefore acknowledges `fsync(2)` while the
bytes are still a dirty file in `/var/cache/rclone`, waiting for
`--vfs-write-back` to elapse before the upload starts.

What that breaks: borg's durability contract is *"if borg exits 0, the segment
is on disk"*. Tooling built on top of fsync — including borg's own
`Repository.commit`/`rollback` and anything doing fsync-then-rename — gets a
false OK. A VM or host that dies inside the write-back window loses segments
that both borg and the kernel reported as durable. This is *worse* than an I/O
error, because an I/O error aborts the job and the alert fires, whereas this
fails silently.

The old comment on `/mnt/nas/borgbackup` ("borg's transactional repo format
tolerates a dropped mount mid-job") only ever covered the error case.

Secondary reasons the mount is a poor fit regardless:

- **Throughput**: borg writes large sequential segments; single-stream rclone
  writes on Filen collapse to a few MiB/s (issue #9130). Parallel chunk upload
  only happens if the backend does it, and a FUSE writeback is one stream.
- **Atomicity**: Filen's `Move` is a three-step UUID dance under a
  backend-global lock, so rename-based atomic commits are not atomic.
- **Space**: with `vfs-cache-mode=full` the local cache must be able to hold the
  working set; a full repo on a 60 GB disk will not fit.
- **No retries** on a partially-completed chunk upload at the VFS layer.

## The correct shape on this fleet

- NAS exports `/volume1/borgbackup/repos` over **NFS** (preferred) or **SMB**.
- `modules/hosts/woody/configuration.nix` mounts that export; the paths in
  `modules/services/borg-server.nix` (`/mnt/nas/borgbackup/<host>`) do not
  change.
- `pricklepants` is the one repo **not** on the NAS: the RNS bridge
  (`services.reticulum.rnshBorg.repoPath`) serves it from woody-local disk
  `/var/lib/borgbackup/pricklepants`, and its `services.borgbackup.repos` ssh
  entry (the ADR-0015 rollback transport) points at that same directory. One
  repository, two transports; `repoPaths` is `lib.unique`d so prune/copy visit
  it once. The 2026-11-18 storage move rewrote the ssh entry to
  `/mnt/nas/borgbackup/pricklepants`, which produced an empty duplicate repo
  and a Filen destination collision — do not re-point it without moving the
  live repo to NFS/SMB first.
- Off-site copies are two `oneshot` units in `modules/services/borg-server.nix`,
  both `rclone copy` (a different animal from mounting: it reads the source
  itself and does its own transfer/retry loop, so the FUSE caveats above do not
  apply):
  - `nas-filen-copy` mirrors only the **declared** borg repos (derived from
    `services.borgbackup.repos`, plus the rnsh bridge repo when it is not
    already declared) to `filen:backup/nas-borgbackup/<repo>`. It must never
    glob the share root: that root also holds Immich media, and the old
    whole-tree job uploaded ~235 G of it and failed after ~16 h every day.
  - `immich-filen-copy` mirrors only the irreplaceable Immich trees, `upload/`
    and `library/`, to the same Filen prefix. `thumbs/`, `encoded-video/` and
    `profile/` are regenerable; `backups/` is the Immich DB dump already pushed
    by `postgresqlBackup`; `myfolder/` and `.Trash-1000` are not Immich data.
- `rclone copy` never deletes, so both cloud copies are append-only: pruning on
  the NAS cannot propagate into the off-site copy.
- Both jobs carry `--bwlimit 4M`, `RuntimeMaxSec=4h` and their own `onFailure`,
  and run one hour apart (`05:30` / `06:30`) so a long media copy cannot starve
  the repo mirror. `*.partial` is excluded: incomplete borg segments are not
  part of a consistent repo and read back as `input/output error` from the NAS.

### Migration order matters

`services.borgbackup.repos` already points at `/mnt/nas/borgbackup/<host>`
(except `pricklepants`, which stays woody-local behind the RNS bridge), and the
current entry is `noauto` + `x-systemd.automount`. If a borg job runs before
the transport is migrated, the automount fires and borg **creates a fresh empty
repo at the destination**. So: set up NFS/SMB → migrate the tree → only then let
the timers run.

### NFS caveat on old DSM

On the end-of-life Synology, do **not** mount with `nolock`. Borg uses lock
files for `Repository` exclusivity; `nolock` silently disables the locking that
prevents two jobs corrupting a repo. Let `lockd`/`statd` work, or accept that
concurrency is the operator's problem.

## Read-only checks

If you want to `borg check` or `borg list` the *off-site* copy, use a
`noauto`, read-only Filen mount created on demand — reading through FUSE has
none of the durability problems above, because nothing is written.

## Related

- [filen-mount-tuning-change](../syntheses/filen-mount-tuning-change.md)
- [rclone-vfs-mount-flags](../sources/rclone-vfs-mount-flags.md)
