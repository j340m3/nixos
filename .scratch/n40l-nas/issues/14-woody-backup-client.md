# 14 — Woody backup client and database dumps

Type: task
Status: open
Blocked by: 11

## Goal

Make `woody` a normal borg client and cover its irreplaceable state, including
logical database dumps, through the aspect-wise `backup.paths` /
`backup.dbPaths` mechanism.

## Work

1. Add `backup.dbPaths` to `modules/nix/backup.nix`; `backup-client.nix`
   creates a `backup-db` job that consumes it and runs before the ordinary
   `backup` job. The ordinary job excludes `dbPaths`.
2. Add `backup-client` to `woody`; add `woody` to `backupHosts`; install its
   sops borg key and public key.
3. Add `config.backup.paths` in the owning aspects, not a woody-only list:
   - Immich: `/var/lib/immich`;
   - Grafana: `/var/lib/grafana`;
   - Prometheus: `/var/lib/prometheus2/data`;
   - loghost: `/persist/rsyslog` during the transition;
   - host identity: `/etc/ssh/ssh_host_*`, `/etc/machine-id`.
4. Change `postgresqlBackup.location` from the Filen mount to a local dump
   directory (e.g. `/var/backups/postgresql`), add it to `backup.dbPaths`, and
   keep `0700` ownership by the database account. The dumps reach Filen through
   the borg repository copy, not a second direct write path.
5. Add Vaultwarden's SQLite dump directory and any other stateful SQLite dump
   directory to `backup.dbPaths`.
6. Exclude raw `/var/lib/postgresql`, Immich caches/ML, artifact-publisher
   output, journald, ACME, `/home/donquezz`, `/var/lib/paperless` and media that
   already lives on `bullseye`.
7. Move `/var/lib/secrets/harmonia.secret`, `/root/.ssh/id_rsa` and
   `/etc/nixos/smb-secrets` into sops. Keep host identity backed up because the
   SSH host key is the sops age identity.
8. Remove `borg-server` from `woody` after all clients have switched.

## Acceptance

- `backup-db` and `backup` both run for `woody` and produce distinct archives in
  the same repository.
- A Postgres dump is present, restore-tested, and not duplicated in the file
  archive.
- Grafana SQLite and Prometheus TSDB are present in the file archive.
- User homes are auto-discovered; `/home/jeromeb` is not listed twice.
- Raw Postgres, caches and excluded paths are absent.
- A dump failure alerts but does not stop the file backup.

## References

- Spec §6.
- Ticket 07 (data placement), ticket 11 (borg server).
