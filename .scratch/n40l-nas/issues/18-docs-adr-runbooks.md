# 18 — Docs, ADR and runbooks

Type: task
Status: open
Blocked by: 09, 10, 11, 12, 13, 14, 15, 16, 17

## Goal

Record the storage-host architecture and the operational procedures so the
system is maintainable without this session's context.

## Work

1. Write an ADR for the N40L storage host (next free number, expected 0023):
   role, ZFS mirror, dataset layout, borg endpoint, rsyslog receiver, offsite
   raw rsync and the rejected alternatives.
2. Update `docs/wiki/index.md` and the relevant concepts/syntheses:
   backup stack, borg transport, observability, web services, fleet misc.
3. Add a restore runbook: borg file restore, database dump restore, Immich and
   Paperless restore, home restore.
4. Add an offsite runbook: DS214 Debian boot, NFS mount, pull, retention,
   power-cycle contact, DSM fallback.
5. Update `HOSTS.md` and any host inventory docs.
6. Run `just docs-check`.

## Acceptance

- The ADR is accepted and linked from the wiki index.
- The wiki no longer describes rclone FUSE as the borg/media path.
- Restore and offsite runbooks are complete enough for another operator.
- `just docs-check` passes.

## References

- Spec §1–§8.
- ADR-0000, ADR-0012, ADR-0018, ADR-0020.
