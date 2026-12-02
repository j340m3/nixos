# Source: services.postgresqlBackup module (nixpkgs master)

`status: current (researched 2026-10-17)`

- Module: `nixos/modules/services/backup/postgresql-backup.nix` — https://raw.githubusercontent.com/NixOS/nixpkgs/master/nixos/modules/services/backup/postgresql-backup.nix
- Consumer: `concepts/backup-stack.md`

## Options

| Option | Default | Notes |
|---|---|---|
| `services.postgresqlBackup.enable` | false | one oneshot service + timer per database |
| `startAt` | `"*-*-* 01:15:00"` | systemd.time spec (cron `period` option removed) |
| `location` | `/var/backup/postgresql` | tmpfiles `d <location> 0700 postgres` |
| `backupAll` | true iff `databases == []` | uses `pg_dumpall` (`pgdumpAllOptions`), file `all.sql.gz` |
| `databases` | [] | per-DB service `postgresqlBackup-<db>` with `pg_dump ${pgdumpOptions}` (default `-C`) |
| `compression` | `gzip` | enum none/gzip/zstd (`--rsyncable` for both compressors) |
| `compressionLevel` | 6 | gzip 1–9, zstd 1–19 (assertion) |

## Semantics from the script

- Per-database **rotating pair**: current `<db>.sql(.gz|.zstd)` and `<db>.prev.*`; before dump: old current → prev, dump goes to `<db>.in-progress.*`, atomically `mv` into place after success. umask 0077 (postgres-only).
- `startAt` is on the systemd service itself (`OnTimer` semantics come from the unit's `startAt` serialization), requires `postgresql.target`.
- Repo usage (`modules/common/postgresBackup.nix`): `enable = true; location = "/mnt/filen/services/postgres/backups/${hostName}"` — a rclone FUSE mount (`filen:services/postgres`) onto which the dumps land; backups of **all** databases (backupAll default). Mount options: automount, 2G vfs-cache-min-free-space, uid/gid postgres, dir-perms 0770, secrets via sops `filen/postgres.conf`.
