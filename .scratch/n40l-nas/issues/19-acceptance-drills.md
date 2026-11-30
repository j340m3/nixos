# 19 — Acceptance and restore drills

Type: task
Status: open
Blocked by: 11, 12, 13, 14, 15, 16, 17, 18

## Goal

Prove the milestone with the acceptance checks and restore drills, then retire
the old primary paths.

## Work

1. Run every acceptance check in spec §9:
   - all borg clients on `bullseye`, `borg check` clean;
   - rsyslog receiving from LAN and mesh;
   - Immich and Paperless healthy on N40L data;
   - home SMB read/write on both clients;
   - offsite seed verified and a file restored;
   - SMART and scrub clean;
   - alerts fire;
   - one restore drill passed.
2. File-level restore: restore a sample into a scratch dataset on `bullseye`.
3. Service-level restore: restore one service on a disposable VM or `woody`.
4. Record evidence (commands, outputs, dates) in this ticket.
5. After the offsite seed and checks pass, make the old Synology copies
   read-only and retire the rclone mounts and `borg-server` on `woody`.
6. Close the wayfinder effort and link the spec, ADR and runbooks.

## Acceptance

- All spec §9 checks pass and are recorded.
- A file-level and a service-level restore have both succeeded.
- The old primary paths are read-only or retired, not silently deleted.
- The effort is closed with links to the spec, ADR and runbooks.

## References

- Spec §8–§9.
- Tickets 11–18.
