# 15 — Immich, Paperless and home migration

Type: task
Status: open
Blocked by: 13, 14

## Goal

Move the media, document and home data from the Synology/rclone mounts to the
N40L datasets with a per-dataset cutover and a tested rollback.

## Work

1. Immich: stop the app; final `rsync` from `/mnt/nas/immich` to
   `/srv/nas/immich`; switch `woody` to the NFS mount; start the app. Verify an
   upload and a read; confirm the Postgres dump covers the database.
2. Paperless: stop the app; final `rsync` to `/srv/nas/paperless`; switch the
   NFS mount; start the app. Verify an upload and a read; confirm the Postgres
   dump.
3. Home: take a brief SMB outage; final `rsync` from `bergmannnas/home` to
   `/srv/nas/home`; switch `woody` and `lenny` to `//bullseye/home`. Verify
   read/write and that no guest access is possible.
4. Keep every old copy read-only until the new path is verified. Record the
   rollback command for each phase.
5. Do not delete the old data until the offsite copy is seeded and the
   pre-retirement checks pass.

## Acceptance

- Immich and Paperless are healthy on the N40L data, with media/documents
  readable and writable.
- The home share is on the N40L and both clients can read/write.
- The old copies are read-only and still available for rollback.
- No application still writes through an rclone FUSE mount.

## References

- Spec §8 phases 3–5.
- Ticket 07 (migration order), ticket 13 (exports).
