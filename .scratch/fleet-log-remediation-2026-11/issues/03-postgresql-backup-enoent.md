# postgresqlBackup wrote nothing for six nights

Status: ready-for-human
Type: bug

## Symptom

`postgresqlBackup-nextcloud.service` on mrpotatohead failed at 01:15 every
night from 2026-11-22 (introduction) to 2026-11-27 — 6/6 runs:

```
line 14: /mnt/filen/services/postgres/backups/mrpotatohead/nextcloud.in-progress.sql.gz:
         Datei oder Verzeichnis nicht gefunden
pg_dump: error: could not write to output file: Datenübergabe unterbrochen (broken pipe)
```

No dump was ever produced at `/mnt/filen/services/postgres/backups/mrpotatohead`.
The unit was silent (`onFailure = []`), so nothing alerted.

## Root cause

nixpkgs creates `services.postgresqlBackup.location` with a **tmpfiles** rule
(`d '<location>' 0700 postgres - - -`). tmpfiles runs at boot, but the Filen
mount is `noauto` + `x-systemd.automount`, so the directory is created on the
local disk underneath the mountpoint. The mount then covers it (visible as
`Directory /mnt/filen/services/postgres to mount over is not empty, mounting
anyway` in the 11-22 boot log). The remote Filen tree had no
`backups/mrpotatohead`, and the generated backup script never runs `mkdir`, so
the shell redirect fails with ENOENT; gzip dies and `pipefail` tears down
`pg_dump` with EPIPE. The `broken pipe` was a symptom, not the cause.

On 2026-11-23 the automount mounted at 01:15:05 and the redirect still failed
one second later, which rules out a transient mount race.

## Fix

- Repo: `modules/system/postgres-backup.nix` now gives every generated
  `postgresqlBackup-<db>` unit
  - `preStart = mkdir -p <location>` (runs as the unit's `postgres` user, so it
    lands on the mounted view), and
  - `onFailure = notify-telegram@postgresqlBackup-<db>.service` so this class of
    failure pages instead of failing silently.
- Operator (done live on 2026-11-27 17:17): `mkdir -p
  /mnt/filen/services/postgres/backups/mrpotatohead`, then a manual
  `systemctl start postgresqlBackup-nextcloud` at 17:18:23 finished in 20.7 s
  (`Deactivated successfully`, 10.5M written) with no ENOENT — the first dump
  exists on Filen.

## Remaining

- mrpotatohead's hourly upgrade is itself broken (issue 02), so the repo fix
  reaches the host only after that is resolved. The live mkdir covers the
  meantime; if the mount is re-created the directory persists on Filen.
- Backup freshness is still unverified by any monitor (`log-watchdog` checks
  log freshness only). Consider a dump-age check, but that is a new feature,
  not part of this fix.
