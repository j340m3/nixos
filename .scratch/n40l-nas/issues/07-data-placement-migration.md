# 07 — Data placement and migration

Type: grilling
Status: resolved
Blocked by: 04, 05, 06

## Question

Which bytes live where, and in what order do they move?

Define the dataset/export map (borg repos, rsyslog, Immich, Paperless, home
share, woody's own backup), quotas and retention, and the migration sequence:
fleet-critical first, then media/home if headroom. For each step: preconditions,
copy/verify command, cutover, rollback and the point of no return.

The offsite set is irreplaceable data only, including all Immich originals
(photos and videos), Paperless documents, and the full `bergmannnas/home`
folder, but excluding regenerable derivatives. Size that set before choosing the
offsite disk layout and upload schedule. Offsite retention is capacity-based
`rsync --link-dest` snapshot pruning on the DS214 (Q98/Q99), not server-side borg
GFS prune; the DS214 runs no borg.

Dataset layout: `borg`, `immich`, `paperless`, `rsyslog` and `home`, one
dataset per data class. The `borg` dataset holds every per-host repository,
including `woody`, plus the special `minetest`, `minecraft-bedrock` and
`pricklepants` repos. There is no separate `woody-backup` dataset and no
separate `db-dumps` dataset: woody is backed up like every other host, and its
database dumps live inside its borg repository. Woody's job covers service
state, configs and real user homes, excluding media already stored on the N40L
and reproducible caches. Keep the Synology `bergmannnas/home` SMB export and
migrate it to the N40L `home` dataset last. Retire the NFS fee share. A future
`share` dataset for additional network folders is optional and out of scope for
the first milestone. The rsyslog receiver moves to the N40L and writes directly
into `rsyslog`; senders keep local disk-assisted queues.

Include the Synology exit: copy everything needed off the NAS first, verify it,
replace the OS if the model is supported, then load only the required data
back. The old disks are not preserved in place. After that, move the Synology
to the relatives and switch to incremental offsite.

Migration order is borg repositories → rsyslog → Immich → Paperless → home.
The NFS fee share is retired instead of migrated. Borg first because it fixes
the silent-fsync problem. Before retiring the Synology, run the checks:
`borg check` passes, a sample restore succeeds, the offsite copy is seeded, and
SMART/scrub are clean. A fixed 30-day observation period is not a gate;
stability evidence is desirable, not required.

Database consistency is part of the map: a ZFS snapshot is crash-consistent,
not application-consistent. Before each backup, write logical dumps of every
stateful database discovered per aspect. Postgres needs `pg_dump`/`pg_dumpall`,
SQLite needs `.backup` or `VACUUM INTO`, and Redis needs RDB/AOF only if its
state is not a pure cache. Physical `pg_basebackup` plus WAL is deferred until a
service needs point-in-time recovery. The dumps land where all borg backups
land: on the storage host (the NAS now, the N40L later) and on Filen. Woody
produces the dumps for its application databases; the N40L snapshot covers media
and borg repositories. Use two borg jobs in the same per-host repository:
`backup-db` for the dumps runs first, then `backup` for homes and application
paths. A dump failure alerts and only skips the DB archive; the file backup
still runs. Both jobs share the repo, key, quota, prune/compact and Filen copy,
with distinct archive names. Keep no local dump history on space-limited hosts:
borg archives carry the history. The offsite pull reads NFS read-only ZFS
snapshots and mirrors the selected datasets (`borg`, `immich`, `paperless`,
`home`, `rsyslog`) raw with `rsync --link-dest`; no borg runs on the DS214
(Q97 A). Restore drills must restore each database, not just files: weekly
`borg check`, quarterly one-service restore, annual full DR. Define restore
drills and the acceptance criteria before anything is deleted.

## Woody backup scope inventory (2026-11-30)

Woody imports `borg-server` but not `backup-client`, and no module sets
`backup.paths`. It is a backup destination and has no borg job backing itself
up. The inventory found these paths:

**Default include (recommended):**

- `/etc/ssh/ssh_host_*` and `/etc/machine-id` — host identity; the SSH host key
  is also the sops age identity.
- `/var/lib/immich` — Immich server state (metadata, jobs, keys); media itself
  is on the NAS.
- `/var/lib/grafana` — Grafana SQLite, currently the only copy of hand-made
  dashboards, users and datasources.
- `/var/lib/secrets/harmonia.secret` — harmonia cache signing key, currently
  outside sops.
- `/root/.ssh/id_rsa` — manual key used by `/etc/rclone-mnt.conf`, currently
  outside sops.
- `/etc/nixos/smb-secrets` — CIFS credentials, currently manual.
- `/home/jeromeb` — real desktop user state.
- `/persist/rsyslog` — live fleet log history during the transition, until the
  N40L receiver takes over.
- `/var/lib/prometheus2/data` — metric history; Q83 B explicitly keeps it in
  scope.

**Default exclude:**

- `/var/lib/postgresql` raw cluster — logical dumps are the restore path.
- `/var/cache/immich`, `/var/lib/immich-ml` — model/runtime caches.
- `/var/lib/artifact-publisher` — regenerated from `/nix/store`.
- `/var/log/journal` — bounded local journal.
- `/var/lib/acme` — DNS-01 reissue.
- `/var/lib/fail2ban`, `/var/lib/nixos`, `/var/lib/systemd`,
  `/var/lib/NetworkManager`, `/var/lib/nfs`, `/var/lib/logrotate`,
  `/var/lib/cups` — reproducible/trivial state.

**Resolved path decisions (Q93–Q95, 2026-11-30):**

- `/home/donquezz` — **20G of real files**, but **excluded from backup and
  offsite** (Q94 C). It stays on woody; it is not deleted.
- `/export/feeshare` — **4.0K, empty**. Retired; nothing to migrate.
- `/var/lib/borgbackup/pricklepants` — **real local repo**, owned `borg:borg`,
  1.8M and active; the RNS bridge serves it. Q93 A keeps it local for now, adds
  it to the prune job and the Filen copy, and moves it to `bullseye` later.
  `/mnt/nas/borgbackup/pricklepants` is a separate rclone FUSE path and must not
  back the RNS bridge: borg on rclone FUSE is unsafe.
- `/var/lib/paperless` — **old SQLite tree** from Jul/Aug 2025 (80M
  `db.sqlite3`, 63M logs, 200M old media). Live Paperless uses Postgres:
  `database.createLocally = true` sets `PAPERLESS_DBENGINE=postgresql` and
  `PAPERLESS_DBHOST=/run/postgresql`, with `dataDir=/mnt/nas/paperless`.
  **Remove `/var/lib/paperless`; do not back it up.** Live state is covered by
  the Postgres dump plus the N40L `paperless` dataset.

**Database dump staging (Q87 B/Q89 A):** each stateful service keeps its own
dump directory; there is no single shared staging area. Add a sibling
`backup.dbPaths` option: stateful services contribute their dump directory
there, `backup-db` consumes it and runs first, and the ordinary `backup` job
consumes `backup.paths` while excluding `dbPaths`. This preserves the two-job
split without storing the same dumps twice in one repository.

**Dump retention and permissions (Q90 A/Q91 A):** keep only the newest dump per
database. Delete older dumps after `backup-db` succeeds; keep them when the borg
job fails so a retry still has data. Dump directories are mode `0700`, owned by
the producing service account, readable only by that account and root. The borg
job runs as root; do not add a shared `backup` group or any world/group-readable
dump tree. The N40L repository tree stays `borg:borg` `0700`, and borg/SSH keys
stay `0400`. Same-account processes can still read that account's dumps;
per-process sandboxing is out of scope for this milestone.

**Retention on `bullseye` (Q96 A):** keep the existing borg policy
(`--keep-within 90d --keep-daily 7 --keep-weekly 4`) and 7 daily ZFS snapshots
for the offsite pull. The DS214 is the long-term archive; revisit the N40L
window after measuring prune/compact time.

**Offsite layout (Q97 A):** the DS214 is a raw `rsync --link-dest` pull target
for `borg`, `immich`, `paperless`, `home` and `rsyslog`, sourced from read-only
N40L snapshots. No borg runs on the DS214. Hardlink snapshots provide versions;
database dumps are already inside the borg repositories. This supersedes the
earlier “borg archives for media and dumps” wording in Q45.

**Offsite version retention (Q98 C/Q99 A):** capacity-based on the DS214. Prune
at 85% used, but always keep at least 7 daily + 4 weekly + 12 monthly
`rsync --link-dest` snapshots; delete the oldest beyond that floor.

**DS214 OS (Q100 B):** minimal Debian + rsync, not NixOS and not DSM. Mainline
Armada XP support and `armada-xp-synology-ds214.dtb` exist; community reports
Debian installs with kernel 5.13.8+. Risks are the Synology bootloader/serial
console, fan/disk monitoring and kernel updates. Stage at home before moving it
offsite; keep a tested DSM recovery path until Debian proves stable.

**Borg repository migration (Q102 A):** raw-copy the existing repositories to
the N40L, stop writes during the copy, verify with `borg check`, then switch
clients one host at a time. Keep the old Synology copy read-only until every
client is verified. Borg 1.4.5 has no `borg transfer`, so this is a raw repo
copy, not an archive transfer.

**Cutover style (Q104 A):** per dataset, stop the writer for the final delta,
switch, verify and resume. Borg stops the server/clients; Immich and Paperless
stop the apps; home takes a brief SMB outage; rsyslog can run live. This gives a
clean point of no return per dataset without a fleet-wide outage.

**Dataset properties (Q105 A):** `ashift=12`, `compression=lz4`, `atime=off`,
`xattr=sa`, `acltype=posixacl`; `recordsize=1M` for `borg` and `immich`, `128K`
for `paperless`, `home` and `rsyslog`; no hard dataset quotas initially, pool
capacity alerts at 80% and 90%, and 7 daily snapshots.

**Milestone acceptance (Q110 A):** every borg client points at `bullseye` and
`borg check` passes; rsyslog receives there; Immich and Paperless data live on
the N40L and the apps are healthy; the home SMB share is on the N40L; the
offsite seed is verified; SMART and scrub are clean; alerts fire; and one
restore drill has passed.

**Critical gaps:** woody has no self-backup; the host identity and three manual
secrets are outside sops; Grafana is non-declarative; live log history is only
on `/persist/rsyslog`; and the `postgresqlBackup` `backupAll` service name means
the module's `mkdir`/`onFailure` override may not attach. Verify the dumps exist
and that failures alert.

**Aspect-wise code representation (Q83):** do not add a monolithic path list to
woody. `modules/nix/backup.nix` already defines the `backup.paths` carrier and
`modules/services/backup-client.nix` appends it to the auto-discovered user
homes. Each owning feature module must contribute its own path:

- Immich aspect → `/var/lib/immich`.
- Grafana aspect → `/var/lib/grafana`.
- Prometheus aspect → `/var/lib/prometheus2/data`.
- Loghost aspect → `/persist/rsyslog` while it is the receiver.
- Host identity → a small system/host-identity contribution, not a woody-only
  list.
- User homes → already auto-discovered by `backup-client.nix`; do not duplicate
  `/home/jeromeb`.

The manual secrets are moved into sops (Q84 A), so they should not become borg
paths. Woody still needs the `backup-client` import and a `woody` entry in
`borg-server.nix`'s `backupHosts`, with the usual sops keypair.

**Investigation results (Q85 A, resolved by Q93–Q95):** the host checks on
2026-11-30 found `/home/donquezz` is 20G of real files but stays excluded from
backup/offsite (Q94 C); `/export/feeshare` is 4.0K and is retired; `/var/lib/paperless`
is the stale Jul/Aug 2025 SQLite tree and is removed, not backed up (Q95); and
`/var/lib/borgbackup/pricklepants` is a real, active local repo owned `borg:borg`
that stays local, is added to prune and the Filen copy, and moves to `bullseye`
later (Q93 A). Do not point the RNS bridge at the rclone FUSE path.

## Answer

Datasets `borg`, `immich`, `paperless`, `rsyslog`, `home`; migration order borg
→ rsyslog → Immich → Paperless → home; per-dataset writer stop, final delta,
switch, verify, resume. `backup.paths` and `backup.dbPaths` are contributed by
the owning aspects; `backup-db` runs first and the ordinary `backup` excludes
dbPaths. Raw borg repo copy, then `borg check`, then one client at a time. Old
copies stay read-only until verified. Acceptance is Q110 A. See
[spec.md](../spec.md) §6/§8 and tickets 11–15/19.
