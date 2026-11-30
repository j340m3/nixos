# N40L NAS — implementation-ready spec

Status: accepted 2026-11-30. This is the implementation-ready result of the
wayfinder session. It is authoritative for the decisions in Q97–Q110; earlier
map bullets that describe borg archives for media, server-side GFS prune, NixOS
on the DS214 or a TBD offsite tunnel are historical and superseded.

Scope: add the HP ProLiant MicroServer N40L as `bullseye`, a managed
storage/backup host, and move the fleet's storage data plane onto it. The
physical build and rollout are carried by the task tickets in section 10. This
document decides and specifies; it does not execute them.

## 1. Goal and non-goals

`bullseye` is a low-power storage appliance. It moves bytes and runs I/O-bound
maintenance; it does not run CPU-heavy work.

In scope:

- ZFS mirror for borg repositories, Immich media, Paperless data, rsyslog and
  the home share.
- Borg server, prune/compact/check, and the offsite pull source.
- rsyslog receiver and archive.
- NFS and SMB exports for the home LAN.
- SMART, ZFS scrub, capacity and backup monitoring.
- Offsite raw `rsync --link-dest` copy to the DS214.

Out of scope:

- Nix builder, CI runner, binary-cache primary, VM host, game server,
  transcoder, large ML/OCR.
- Public-facing services.
- Moving Immich/Paperless applications, Prometheus/Grafana, harmonia serving or
  the artifact publisher off `woody` in this milestone.
- Replacing borg with restic.

## 2. Hardware and first build

Base machine: HP ProLiant MicroServer Gen7 N40L, AMD Turion II Neo N40L
(2 cores, 1.5 GHz), 2 DDR3 ECC UDIMM slots, four 3.5" bays, one full-height
5.25" bay, five internal SATA ports plus one rear eSATA, PCIe Gen2 x16 and x1,
single 1 GbE, 150 W PSU, no IPMI.

First build:

| Item | Decision |
|---|---|
| Data pool | ZFS 2× 8 TB CMR mirror, 8 TB usable; two bays free for a second mirror later |
| Boot | 240 GB-class 2.5" SATA SSD in the 5.25" bay, using the optical SATA port |
| RAM | Keep the installed RAM; record size, part numbers and ECC status. Revisit 2×8 GB ECC only if needed |
| BIOS | Flash the community modded BIOS if the board is not already running it; check the installed version first and keep a USB recovery path |
| HBA | None in the first build; both PCIe slots stay free |
| UPS | Deferred; no UPS/NUT in the first milestone |
| Encryption | Plaintext at rest for the first milestone; encrypted storage is the eventual target, chosen later |

Do not buy the 8×2.5" ToughArmor cage. If six 3.5" data drives are ever needed,
the expansion is a 2-port SATA HBA in the x1 slot plus a 2×3.5" adapter in the
5.25" bay, with the boot SSD moved under the bay.

Disk purchase waits for price alerts rather than buying at current elevated
prices: 8 TB CMR only; avoid the Seagate `ST8000DM004` (SMR). Preferred source is
shucked WD Elements/Easystore; recertified enterprise is the fallback. Alert
thresholds are ≤€25/TB external CMR and ≤€20/TB recertified. Buy two matching
drives when a threshold is hit.

Burn-in before creating the pool: `smartctl -x`, `smartctl -t long`,
`badblocks -wsv` on each drive, then create the pool and run a full scrub.
Reject any drive with a SMART failure or a badblocks error.

## 3. Host identity and fleet integration

| Property | Value |
|---|---|
| Host name | `bullseye` |
| Nebula mesh IP | `10.0.0.9` |
| LAN address | Reserved on the FRITZ!Box |
| Role | Storage/backup appliance; not a builder |
| Update model | `artifact-update` with the local `nixos-upgrade` fallback; must update without `woody` (ADR-0000) |
| Base aspects | `system-default`, `sops`, `nebula`, `run0-admin`, `node-exporter`, `smartd`, `artifact-update`, storage aspects |

Add `bullseye` to `modules/global/_constants.nix` (host IP and any relevant
sets) and to `HOSTS.md`. Create `modules/hosts/bullseye/configuration.nix` and
`modules/hosts/bullseye/flake-parts.nix` in the same shape as the other hosts.
Set a unique `networking.hostId` for ZFS and the fleet's current
`system.stateVersion` convention.

Boot layout: ext4 `/` and `/boot` on the 2.5" SSD, legacy GRUB, data pool
imported by `boot.zfs.extraPools = [ "nas" ]`. The boot disk only needs the OS,
a few generations and logs; it is not part of the data pool.

The host does not run `backup-client`: its OS/configuration is reproducible from
the flake and sops, and its data is covered by ZFS and the offsite copy. Escrow
the host SSH keys, the Nebula identity and any borg/ZFS keys.

## 4. Storage

### 4.1 Pool

Pool name `nas`, a two-disk mirror of the two 8 TB data drives. Use
`/dev/disk/by-id/...` paths, never kernel names.

```sh
zpool create -o ashift=12 \
  -O compression=lz4 -O atime=off -O xattr=sa -O acltype=posixacl \
  nas mirror /dev/disk/by-id/ata-DISK1 /dev/disk/by-id/ata-DISK2
```

`sync=standard` stays the default; never `sync=disabled`. Keep the default
`failmode=wait`.

### 4.2 Datasets

| Dataset | Mountpoint | recordsize | Exposure |
|---|---|---|---|
| `nas/borg` | `/srv/nas/borg` | 1M | Local to the borg server; no NFS/SMB |
| `nas/immich` | `/srv/nas/immich` | 1M | NFS read-write to the home LAN for `woody` |
| `nas/paperless` | `/srv/nas/paperless` | 128K | NFS read-write to the home LAN for `woody` |
| `nas/rsyslog` | `/srv/nas/rsyslog` | 128K | Local to the rsyslog receiver |
| `nas/home` | `/srv/nas/home` | 128K | SMB `home`, LAN only |

No hard dataset quotas initially. Pool capacity alerts at 80% and 90%.

### 4.3 Properties

Set on the pool so they inherit: `compression=lz4`, `atime=off`, `xattr=sa`,
`acltype=posixacl`, `ashift=12`. Set `recordsize` per dataset as above.
Set `snapdir=visible` on every dataset so the offsite NFS client can read
`.zfs/snapshot/<name>/`.

ARC: set `zfs.zfs_arc_max` to 4 GiB by default (`4294967296`). If the inventory
shows 16 GB and the host is stable, revisit; do not leave ARC uncapped on 8 GB.

### 4.4 Snapshots and scrub

- One recursive daily snapshot after both borg jobs finish:
  `zfs snapshot -r nas@daily-$(date +%F)`.
- Keep 7 daily snapshots; destroy older `daily-*` snapshots.
- The offsite pull reads the latest snapshot. More frequent snapshots add little
  while the underlying jobs are daily.
- Run `zpool scrub nas` monthly, and `smartctl -t long` on each drive monthly.
- SMART and scrub results feed monitoring; a scrub with errors is an alert, not
  a silent event.

### 4.5 Capacity

No quotas. Alert at 80% and 90% used. The second mirror is added when the pool
approaches the alert threshold or when the offsite set outgrows the DS214;
adding a mirror pair is a stripe extension, not a RAIDZ reflow.

## 5. Services on `bullseye`

### 5.1 Borg server

`services.borgbackup.repos` holds the per-host repositories under
`/srv/nas/borg/<repo>`. Repositories:

- Generic per-host: `lenny`, `rex`, `zurg`, `slinky`, `buzz`, `woody`.
- Special: `minetest`, `minecraft-bedrock`, `pricklepants`.

Add `woody` to `backupHosts`. Keep append-only forced commands
(`borg serve --restrict-to-repository . --append-only`) and the existing 50 GB
per-host quota initially; raise the quota for `woody` if the first archives
approach it. Clients point at `borg@10.0.0.9:<repo>`; the repository string
omits the port because `BORG_RSH` supplies `-p 42069`.

Server-side maintenance:

- `borg-prune` weekly, Sunday 03:30:
  `borg prune --keep-within 90d --keep-daily 7 --keep-weekly 4` then
  `borg compact`, over all repositories.
- `borg check` weekly; a failure alerts via Telegram. Keep the check off the
  busiest hours.
- `nas-filen-copy` daily, copying `/srv/nas/borg` to
  `filen:backup/nas-borgbackup` with no deletes; sops secret
  `filen/postgres.conf`. This is the cloud copy of the borg repositories and
  therefore of the logical database dumps.
- Move the `pricklepants` RNS bridge (`rnsh-borg`) with its repository to
  `bullseye`; keep the ADR-0017 scoping (restricted repository, sops rpc key,
  allowlist, sandbox). Do not point it at an rclone FUSE path.

Do not run a borg job for `bullseye` itself.

### 5.2 rsyslog

`bullseye` runs the rsyslog receiver, not just the archive. It writes directly
to `/srv/nas/rsyslog/<host>/*.log`. The `loghost` aspect is parameterized so the
same module can run on `woody` during the transition and on `bullseye`
afterwards.

Senders keep a local disk-assisted queue so a `bullseye` outage does not
silently drop logs:

```
$ActionQueueType LinkedList
$ActionQueueFileName bullseye-forward
$ActionResumeRetryCount -1
$ActionQueueSaveOnShutdown on
```

Retention: keep the existing weekly rotation and 8 weeks of history unless the
log volume forces a change. Log analysis is a later layer; rsyslog remains the
system of record.

### 5.3 NFS

Use NFSv4.2, fixed port `2049`, `sync`, `no_subtree_check`, `root_squash`.

| Export | Client | Mode |
|---|---|---|
| `/srv/nas/immich` | home LAN (`192.168.178.0/24`) for `woody` | read-write |
| `/srv/nas/paperless` | home LAN (`192.168.178.0/24`) for `woody` | read-write |
| `/srv/nas` (snapshot view) | `10.0.0.12` only (DS214) | read-only, `no_root_squash`, `crossmnt` |

The DS214 export is a single-host rule, not a mesh-wide export. `no_root_squash`
is required because the borg repository tree is `borg:borg` mode `0700` and the
DS214 pulls as root; the export is read-only and firewalled to one IP. Keep the
NFS rule LAN plus `10.0.0.12`; do not open NFS to the whole mesh.

Create `immich` and `paperless` users/groups on `bullseye` with the same
UID/GID as on `woody` so NFS ownership is preserved.

`woody` mounts `/srv/nas/immich` at `/mnt/nas/immich` and
`/srv/nas/paperless` at `/mnt/nas/paperless` with `_netdev,nofail`,
`x-systemd.automount`, `vers=4.2`, `hard`. Replace the rclone SFTP mounts; do
not keep a second write path.

### 5.4 SMB

`services.samba` exports `home` from `/srv/nas/home`, LAN only, no guest
access, SMB2/3 minimum. Preserve the existing credentials and permissions; move
the credentials currently in `/etc/nixos/smb-secrets` into sops. `woody` and
`lenny` mount `//bullseye/home` instead of `//bergmannnas/home`.

The NFS fee share is retired; `/export/feeshare` was empty and is not migrated.
Additional network folders are a separate future feature after the N40L is
stable.

### 5.5 Monitoring

Run `node_exporter`, `smartd`, ZFS pool/scrub metrics and borg job/check
metrics. `woody`'s Prometheus scrapes `10.0.0.9:9100`; use a ZFS exporter or a
textfile collector for pool capacity, health and scrub state. Alerts:

- Pool capacity >80% and >90%.
- Pool health not `ONLINE`; scrub errors; SMART failure or reallocated sectors.
- Borg job failure, `borg check` failure, prune/compact failure.
- rsyslog receiver down or log volume abnormal.
- DS214 offsite pull stale or failed.
- UPS status is deferred with the UPS itself.

Telegram is the alert channel, consistent with the rest of the fleet.

### 5.6 Firewall

Allow only:

| Port | Source | Purpose |
|---|---|---|
| `42069/tcp` | home LAN and known borg client mesh IPs: `lenny`, `rex`, `zurg`, `slinky`, `buzz`, `woody`, `jessie`, `pricklepants` | SSH and borg |
| `2049/tcp` | home LAN and `10.0.0.12` only | NFS |
| `445/tcp` | home LAN | SMB |
| `9100/tcp` | `10.0.0.3` (`woody`) | node_exporter scrape |
| `514/tcp` and `514/udp` | home LAN and mesh | rsyslog |

Port `22` is `endlessh`, the SSH tarpit; borg does not use it. The `borg` user
stays constrained by the forced append-only `borg serve` command.

### 5.7 Updates

`bullseye` imports `artifact-update` and the local `nixos-upgrade` fallback. It
must update itself with no other host online. It is not a builder and does not
join the build-host roster.

## 6. Backup model

### 6.1 `backup.paths` and `backup.dbPaths`

`modules/nix/backup.nix` already carries `backup.paths`. Add a sibling
`backup.dbPaths` option. Each stateful service contributes its own dump
directory through the owning aspect; do not hard-code a monolithic list on
`woody`.

| Aspect | Contributes | Job |
|---|---|---|
| Immich | `/var/lib/immich` (server state; media is on `bullseye`) | `backup` |
| Grafana | `/var/lib/grafana` (SQLite; dashboards, users, datasources) | `backup` |
| Prometheus | `/var/lib/prometheus2/data` | `backup` |
| loghost | `/persist/rsyslog` during the transition | `backup` |
| host identity | `/etc/ssh/ssh_host_*`, `/etc/machine-id` | `backup` |
| Postgres | logical dump directory, e.g. `/var/backups/postgresql` | `backup-db` |
| Vaultwarden | its SQLite dump directory | `backup-db` |
| other SQLite services | their `.backup`/`VACUUM INTO` directory | `backup-db` |

User homes are auto-discovered by `backup-client.nix`; do not add
`/home/jeromeb` again. Exclude:

- Raw Postgres cluster (`/var/lib/postgresql`); the logical dumps are the
  restore path.
- Immich caches and ML data, artifact-publisher output, journald, ACME and
  trivial system state.
- `/home/donquezz` (real files, but explicitly excluded from backup and
  offsite; it stays on `woody`).
- `/var/lib/paperless` (stale SQLite tree, removed; live Paperless uses
  Postgres and `/srv/nas/paperless`).
- Media that already lives on `bullseye`; it gets the offsite copy instead.

Manual secrets still outside sops (`/var/lib/secrets/harmonia.secret`,
`/root/.ssh/id_rsa`, `/etc/nixos/smb-secrets`) are moved into sops. Until then,
they are backed up as files; host identity is always backed up because the SSH
host key is the sops age identity.

### 6.2 Jobs

Two borg jobs per host, in the same per-host repository:

1. `backup-db` consumes `backup.dbPaths`, runs first, archive name
   `<host>-db-<timestamp>`.
2. `backup` consumes `backup.paths` plus the auto-discovered user homes,
   excludes `backup.dbPaths`, runs after, archive name
   `<host>-files-<timestamp>`.

A dump failure alerts but does not stop the file backup. Both jobs share the
repository, sops key, quota, server-side prune/compact and Filen copy. Keep only
the newest dump per database; delete older dumps after `backup-db` succeeds,
and keep them if the borg job fails so a retry has data.

Dump directories are mode `0700`, owned by the producing service account,
readable only by that account and root. The borg job runs as root. The N40L
repository tree is `borg:borg` `0700`; keys are `0400`; there is no shared
`backup` group.

### 6.3 `woody`

`woody` gains `backup-client`, a sops borg key and a public key under
`secrets/common/ssh/woody/borg:woody.pub`; it is added to `backupHosts`.
`woody` keeps Immich/Paperless applications and databases, Prometheus/Grafana,
mosquitto, the artifact publisher and harmonia serving. After every client has
switched, remove `borg-server` from `woody`; until then it can keep serving
unswitched clients.

### 6.4 Secrets

- N40L host: sops file `secrets/hosts/bullseye/secrets.yaml` (Nebula identity,
  any host secrets), host SSH keys escrowed, `filen/postgres.conf` for
  `nas-filen-copy`.
- Borg server: authorized public keys under
  `secrets/common/ssh/<client>/borg:<client>.pub` for every client, including
  `woody`.
- Clients: borg private key in `secrets/hosts/<client>/secrets.yaml` under the
  existing `borg/backup` key name.
- DS214: Nebula identity and SSH key on the DS214 only; no offsite write
  credential on `bullseye`.

## 7. Offsite DS214

### 7.1 Role

The DS214 is the offsite **raw rsync pull target**. It runs minimal Debian,
not NixOS and not DSM. It pulls read-only N40L snapshots with
`rsync --link-dest`; there is no borg on the DS214 and no offsite write
credential on the N40L.

DS214 facts: 2 bays, Marvell Armada XP dual-core 1.066 GHz, 512 MB DDR3, 1 GbE.
NixOS is impractical; Debian armhf is the chosen path, with hardened DSM as the
fallback if the port fails. Do not buy a separate offsite x86 box.

### 7.2 Debian

- Debian armhf, kernel 5.13.8 or newer, device tree
  `armada-xp-synology-ds214.dtb`.
- `mdadm` RAID1 + ext4 on the two disks; `rsync`, `nfs-common`,
  `openssh-server`, Nebula armhf.
- Keep a tested DSM recovery path and serial-console notes. Stage the port at
  home, prove a real `rsync --link-dest` pull, reboot it, and pull the power
  once before moving it offsite.
- Fan/disk monitoring and kernel updates are known risks; add a small
  monitoring check and keep the DSM fallback until Debian is proven stable.

### 7.3 Network

DS214 joins Nebula as a normal member with static mesh IP `10.0.0.12`.
Lighthouses handle NAT traversal. It mounts the N40L export read-only at
`/mnt/bullseye` with NFSv4.2. The N40L exports only to that IP. Keep the
transport replaceable for the later borg-over-RNS work.

### 7.4 Pull and retention

The N40L sets `snapdir=visible`; the DS214 reads
`/mnt/bullseye/<dataset>/.zfs/snapshot/<snap>/`.

For each of `borg`, `immich`, `paperless`, `home`, `rsyslog`:

```sh
rsync -aH --delete --numeric-ids \
  --link-dest="/srv/offsite/$dataset/$previous" \
  "/mnt/bullseye/$dataset/.zfs/snapshot/$snap/" \
  "/srv/offsite/$dataset/$new/"
```

Each run creates a hardlink snapshot. Retention is capacity-based: prune at 85%
used, but always keep at least 7 daily + 4 weekly + 12 monthly snapshots; delete
the oldest beyond that floor. The offsite copy keeps version history, so source
corruption does not propagate.

Seed locally over the LAN before moving the DS214 to the relatives; verify the
copy, then switch to incremental pulls over the WAN. If the offsite set is
8–16 TB, use 2×16 TB in the DS214; if it exceeds 16 TB, reduce the offsite scope
or use Filen/cloud for overflow. Do not silently drop media.

### 7.5 Remote recovery

The relatives power-cycle the DS214 if it hangs. There is no smart plug and no
extra local controller. Wake-on-LAN does not cross Nebula/WAN (it is a Layer-2
broadcast), and it cannot recover a hang. Document the contact and the
power-cycle procedure.

## 8. Migration

Order: borg → rsyslog → Immich → Paperless → home. Keep every old copy
read-only until the new path is verified.

| Phase | Stop | Copy / switch | Verify |
|---|---|---|---|
| 0. Build | — | BIOS, disks, ZFS, host config, network, monitoring | `just check`, host boots, pool healthy |
| 1. Borg | Stop writes during the raw repo copy | Copy existing repos to `/srv/nas/borg`; switch clients one at a time to `borg@10.0.0.9` | `borg check` each repo; sample restore; old Synology copy read-only |
| 2. rsyslog | No full stop; senders can run live | Enable receiver on `bullseye`; copy old archive; update sender target; keep local queues | Test message from LAN and mesh; old archive readable |
| 3. Immich | Stop Immich app | Final rsync `/mnt/nas/immich` → `/srv/nas/immich`; switch `woody` mount to NFS; start app | Upload/read a photo; DB dump covers Postgres |
| 4. Paperless | Stop Paperless app | Final rsync → `/srv/nas/paperless`; switch mount; start app | Upload/read a document; DB dump covers Postgres |
| 5. home | Brief SMB outage | Final rsync `bergmannnas/home` → `/srv/nas/home`; switch `woody`/`lenny` SMB mounts | Read/write a file; no guest access |
| 6. Offsite | — | Port DS214 to Debian, join Nebula, seed locally, move offsite | `rsync --link-dest` snapshot exists; restore a file; reboot/power-cycle test |

Borg is a raw repository copy, not a `borg transfer` (borg 1.4.5 has no such
command). Stop writes during the copy. Keep the old Synology copy read-only
until every client is verified. If a client must roll back after new archives
exist on `bullseye`, copy the updated repository back; the frozen old copy does
not contain those archives.

Before retiring the Synology as the primary, run all checks: `borg check`
passes, a sample restore succeeds, the offsite copy is seeded, SMART and scrub
are clean. Do not make a fixed 30-day observation period a gate.

## 9. Acceptance

The milestone is done when:

- Every borg client points at `bullseye` and `borg check` passes for every
  repository.
- rsyslog receives on `bullseye`; a test message from LAN and mesh appears.
- Immich and Paperless data live on `bullseye` and both applications are
  healthy.
- The home SMB share is on `bullseye`; `woody` and `lenny` can read/write.
- The offsite seed is verified; a file can be restored from the DS214.
- SMART and `zpool status`/scrub are clean.
- Capacity, SMART, borg and offsite alerts fire.
- One restore drill has passed: file-level on `bullseye` into a scratch dataset,
  service-level on a disposable VM or `woody`.
- `just check` passes; `just docs-check` passes after the docs updates.

## 10. Task tickets

Implementation is split into these `task` tickets. They are blocked by the
hardware/site inventory (ticket 08) until its facts are filled in.

| Ticket | Work |
|---|---|
| 09 | `bullseye` host skeleton: host module, constants, `HOSTS.md`, sops, Nebula, SSH, firewall, updates, base monitoring |
| 10 | Storage bring-up: BIOS, burn-in, ZFS pool, datasets, properties, snapshots, scrub, ARC |
| 11 | Borg server: repositories, append-only keys, prune/check, `nas-filen-copy`, `pricklepants` RNS bridge, repository migration |
| 12 | rsyslog receiver: parameterize `loghost`, enable on `bullseye`, sender queues, archive migration |
| 13 | NFS/SMB: exports, UID/GID parity, `woody`/`lenny` mounts, SMB credentials in sops |
| 14 | `woody` backup client: `backup-client`, `backupHosts`, `backup.paths`/`backup.dbPaths`, Postgres dumps, secrets into sops |
| 15 | Data migration: Immich, Paperless and home, with per-dataset cutover and rollback |
| 16 | DS214 offsite: Debian port, Nebula `10.0.0.12`, read-only NFS, `rsync --link-dest`, retention, local seed, fallback |
| 17 | Monitoring/alerts: ZFS capacity/health/scrub, SMART, borg, rsyslog and offsite stale alerts |
| 18 | Docs/ADR/runbooks: ADR for the storage host, wiki updates, restore and power-cycle runbooks |
| 19 | Acceptance and restore drills: run the section 9 checks, record evidence, close the milestone |

## 11. Open inputs

These are facts, not design decisions; they do not change the architecture:

- Ticket 08: N40L RAM size/part numbers/ECC, BIOS version/modded status, disk
  and caddy state, POST/PSU, DS214 DSM/capacity/used space/disks/SMART,
  site wiring/UPS/FRITZ!Box/guest connectivity, relatives' upload/power/router.
- Measured size of the offsite set and DS214 free capacity; choose 2×8 TB or
  2×16 TB accordingly.
- Final disk model and purchase timing when price alerts hit.
- Offsite upload budget and initial-seed window.
- UID/GID parity for `immich` and `paperless`; exact LAN IPs for `woody` and
  `lenny`.
- Sops key material and escrow for the host identity, Nebula and borg keys.
- DS214 Debian port result; fallback is hardened DSM plus `rsync` over SSH.

## 12. Risks and mitigations

| Risk | Mitigation |
|---|---|
| DS214 Debian port fails or is unstable | Keep DSM recovery; fallback to hardened DSM as a raw `rsync` target; do not buy an x86 box |
| DS214 512 MB RAM / old CPU | Raw `rsync`, no borg, no NixOS; capacity-based retention |
| N40L CPU is slow for `borg check`/prune | Run off-hours; weekly check, not continuous; shorten retention later if painful |
| Disk prices stay high | Wait for alerts; buy two matching drives; recertified enterprise fallback |
| NFS root access to borg repos | Export read-only to one IP (`10.0.0.12`), firewalled; no offsite write credential on `bullseye` |
| No UPS | Deferred; ZFS is copy-on-write and `sync=standard`; rely on scrub, SMART and tested backups |
| Single 1 GbE | Fine for nightly backups and media; not a 10 GbE host |
| Stale map bullets | This spec and Q97–Q110 are authoritative; do not copy Q20/Q35/Q45/Q52 wording |
