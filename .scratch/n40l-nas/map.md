# N40L NAS — wayfinder map

## Destination

A decision plus an implementation-ready spec for adding the HP ProLiant
MicroServer N40L to this flake as a managed storage/backup host. Reaching the
end means the role, hardware/BOM, ZFS and dataset layout, network and offsite
topology, data placement, migration/cutover and validation are decided, and the
resulting Nix configuration and rollout are specified as task tickets.

Implementation and physical cutover are carried as later `task` tickets; this
map decides and specifies, it does not execute them.

**Implementation spec:** [spec.md](spec.md). It is authoritative for Q97–Q110;
earlier bullets that describe borg archives for media, server-side GFS prune,
NixOS on the DS214 or a TBD offsite tunnel are historical and superseded.

## Notes

- Repo: dendritic flake-parts; hosts live in `modules/hosts/<name>`; checks via
  `just check`; secrets via sops. ADR-0000 (update independence), ADR-0012
  (neglect tolerance), ADR-0018 (artifact-first updates), ADR-0020 (local
  `flake.lock`) constrain the design.
- Current storage: `woody` runs `borg-server`, but the borg repos, Immich and
  Paperless media, and the rsyslog archive live on the end-of-life Synology
  `bergmannnas` through rclone SFTP/FUSE mounts. The vault records that borg
  over rclone FUSE is a silent-fsync bug. There is no managed storage host, and
  `woody` itself is not in `backupHosts`.
- N40L: 2-core Turion II Neo 1.5 GHz, 2 DIMM slots (8 GB official, 16 GB
  community-proven DDR3 ECC UDIMM), 4× 3.5" non-hot-swap bays plus a full-height
  5.25" optical bay for a 2.5" boot SSD, five internal SATA ports (four bays plus
  the optical port) and one rear eSATA, PCIe Gen2 x16 and x1 slots (both free on
  the bare machine), single 1 GbE, no IPMI, roughly 25–50 W. Drives above 2 TB
  generally need a modded BIOS or a PCIe SATA/HBA.
- User preferences: bang-for-buck; incremental migration rather than a big
  bang; Synology moved to relatives as an offsite target if tooling,
  connectivity and hardening are feasible; storage-first plus slow/cheap
  background jobs over stored data; no compute-heavy roles; move bytes, not CPU
  work.
- Skills for sessions: `research`, `grilling`, `domain-modeling`.

## Decisions so far

- **Destination:** decision + implementation-ready spec only; config and
  rollout are later `task` tickets.
- **Migration:** start with fleet-critical data (borg repos and rsyslog); add
  media and home shares only if headroom and confidence allow. User explicitly
  chose to start slowly and grow into the Synology's current footprint.
- **Role:** storage appliance that primarily serves data, plus long-running,
  non-compute-intensive background jobs over that data. Not a builder, cache,
  VM host, game server or transcoder.
- **Capability envelope (01, resolved):** comfortable with ZFS mirror/RAIDZ1
  (ARC capped), NFS/SMB, borg server/prune/compact/check, rsyslog, rclone/restic,
  smartd, node_exporter and light containers. Immich/Paperless app hosting,
  harmonia serving, small Prometheus and RAIDZ1 are possible with caveats.
  Avoid transcoding, game servers, Nix builds/CI, VMs, large ML/OCR, public
  services and 10 GbE. Evidence and the full table are in
  [01 — Capability envelope](issues/01-n40l-capability-envelope.md).
- **Placement:** N40L stays at home as the primary storage host, wired, Nebula
  member with a static LAN IP; NFS/SMB LAN-only, borg over the mesh. The
  Synology moves to the relatives later as the offsite copy once the N40L is
  burned in and trusted.
- **Guest isolation (Q21/Q25):** guests use guest Wi-Fi only, and stock
  FRITZ!OS guest isolation is accepted. No managed switch and no extra firewall:
  avoid adding a point of failure. Exact FRITZ!Box model goes in ticket 08; the
  fallback if guest isolation proves inadequate is a host firewall on the NAS,
  not new network hardware.
- **Synology offsite:** target is offsite at relatives, contingent on DSM
  tooling, a working tunnel/connection and credible hardening. Fallback is a
  local second copy or Filen-only offsite.
- **Security posture (Q19/Q23):** an EOL DSM is not acceptable long-term,
  because the NAS sits on a home LAN with guest devices. All four threats are in
  scope — guest/compromised LAN device, internet scanning, ransomware reaching
  the backup target, and physical theft — with the guest-LAN and ransomware
  cases primary. No airgap.
- **Synology OS replacement (Q20 B/Q22 C):** replace DSM if the exact model is
  supported; the owner is willing to do the port. Do **not** buy a separate
  offsite x86 box. If the model is unsupported, harden and isolate DSM until it
  dies, then revisit hardware. Exact path depends on the model from ticket 08.
  Preferred replacement is **NixOS**; fallback is a minimal Debian + ZFS build
  (Q24 A → D), chosen for simplicity and reliability. The DS214's 512 MB RAM
  makes NixOS impractical; Debian is the only realistic Linux path, and even
  that may not be worth the port. If borg cannot run comfortably, keep DSM
  hardened and use the DS214 as a raw rsync target instead.
- **Guest isolation (Q25 A):** guests use guest Wi-Fi only, and stock FRITZ!OS
  guest isolation is accepted. No managed switch or extra firewall; avoid adding
  a new point of failure.
- **Backup tool (Q26/Q28/Q32):** confirmed **borg** as the uniform fleet
  standard; do not rework the backup strategy. Restic is only a fallback for the
  case where the Synology stays on DSM and cannot run a borg server. Restic can
  enforce append-only via `rest-server --append-only` (or `rclone serve restic`),
  but not over plain SFTP; its append-only mode also has a known
  retention-integrity caveat where a compromised client can plant backdated
  snapshots. Borg's native `borg serve --append-only` is the stronger fit and is
  already integrated.
- **Offsite transport (Q29/Q36 B):** host-to-N40L stays **push** (borg clients
  push to the N40L, append-only). The offsite leg is **pull via a read-only
  export**: the offsite box initiates over Nebula/WireGuard, the N40L exports
  read-only ZFS snapshots to the offsite mesh IP, and the offsite box runs
  `borg create` locally with the repo key and prune credential. The N40L holds
  no offsite credentials, so a compromised N40L cannot read or delete the
  offsite history; it can still poison new source snapshots and read the data
  it exports. Do **not** convert every host job to pull: that would give the
  N40L read credentials to every machine and worsen the blast radius. Push plus
  append-only remains the simpler fallback, protecting deletion but not
  confidentiality and not preventing junk appends or disk filling.
- **Offsite scope (Q30/Q34):** irreplaceable data only — service state, real
  user homes, borg repositories, configs, and irreplaceable media: **all Immich
  originals** (photos and videos), Paperless original documents. Exclude
  regenerable derivatives (thumbnails, transcodes, OCR/cache) and reproducible
  artifacts. Media makes the offsite capacity/upload budget a first-class
  constraint.
- **Offsite retention (Q35 B):** server-side GFS prune (daily/weekly/monthly)
  with a prune credential that never lives on the N40L.
- **Database consistency (Q37/Q38/Q39/Q40):** snapshots alone are not
  application-consistent. Every stateful database is discovered per aspect and
  gets a logical dump before the backup: `pg_dump`/`pg_dumpall` for Postgres,
  SQLite `.backup`/`VACUUM INTO`, and Redis RDB/AOF only if Redis state is not
  merely a cache. Physical `pg_basebackup` plus WAL is deferred until a service
  needs point-in-time recovery. The dumps land where all borg backups land: on
  the storage host (the NAS now, the N40L later) and on Filen. Application
  databases currently live on `woody`, so woody produces their dumps; the N40L
  snapshot covers media and borg repositories. Restore drills must restore each
  database, not just files.
- **Dump execution and retention (Q41/Q42/Q43/Q44):** two borg jobs write into
  the same per-host repository: `backup-db` for the logical dumps runs first,
  then `backup` for homes and application paths. A dump failure alerts and only
  means the DB job produces no new archive; the file backup still runs, so one
  broken database does not stop the host's backup. The two jobs share the repo,
  key, quota, server-side prune/compact and Filen copy; they use distinct
  archive names. No separate repository per database. Keep no local dump
  history — some hosts are space-limited; the borg archives carry the long
  history. The offsite pull reads NFS read-only ZFS snapshots of the storage
  host.
- **Offsite borg repositories (Q45 B):** mirror the repositories raw from the
  read-only snapshot, and use borg archives for media and dumps. The offsite box
  keeps snapshot/version history of the mirror so source corruption does not
  propagate. Nested borg (repository files inside an offsite borg archive) is
  the fallback only if the offsite box cannot provide cheap versioning.
- **Offsite versioning (Q47):** ZFS snapshots on the offsite box if it runs
  NixOS + ZFS; otherwise `rsync --link-dest` hardlink snapshots. Timestamped
  full copies are only acceptable for a very small repository.
- **Offsite initial seed (Q82 A):** seed the DS214 locally over the LAN before
  moving it to the relatives, verify the copy, then switch to incremental
  updates over the WAN. This assumes the DS214's disks and capacity are
  sufficient; ticket 08 confirms that before the seed.
- **Snapshot cadence (Q48 A):** one N40L snapshot per day, after both
  `backup-db` and `backup` finish. The offsite pull takes that snapshot; more
  frequent snapshots add little while the underlying borg jobs are daily.
- **Restore drills and checks (Q46 A):** weekly `borg check`, a quarterly
  restore of one service, and an annual full DR restore. This closes the
  current gap where the fleet prunes and compacts but never verifies or
  restores.
- **Host identity (Q49 A):** host name `bullseye`, Toy Story naming convention;
  mesh IP `10.0.0.9`; LAN address reserved on the FRITZ!Box.
- **Dataset layout (Q50 A, corrected):** one ZFS dataset per data class:
  `borg` (all per-host repositories, including `woody`, plus the special
  `minetest`, `minecraft-bedrock` and `pricklepants` repos), `immich`,
  `paperless`, `rsyslog`, and `home` (the kept Synology home folder). There is
  **no** separate `woody-backup` dataset: woody gets the same per-host borg repo
  and `backup`/`backup-db` jobs as every other host. There is no separate
  `db-dumps` dataset either: the dumps live inside the borg repositories.
  Woody's borg job covers its service state, configs and real user homes, and
  excludes media already stored on the N40L and reproducible caches. A future
  `share` dataset for additional network folders is optional and separate.
- **At-rest encryption (Q51):** accept plaintext at rest for the first
  milestone, matching the current fleet's `encryption.mode = "none"`. The
  definitive eventual target is encrypted storage, either disk encryption or
  encrypted borg repositories; choose which once the N40L is stable. This is a
  deliberate deferred decision, not a permanent rejection.
- **Offsite tunnel (Q52):** TBD. The owner is developing a borg-over-RNS
  transport; until that exists, the offsite leg follows the same transport as
  the rest of the fleet's backups (Nebula SSH). Do not hard-code a tunnel choice
  into the offsite design yet; keep the transport replaceable.
- **Migration order (Q53 A):** borg repositories → rsyslog → Immich → Paperless
  → home. Borg first because it fixes the silent-fsync problem; media and home
  only after the backup path is trusted.
- **Go/no-go before retiring the Synology (Q54 C):** run all the checks — borg
  check passes, a sample restore succeeds, the offsite copy is seeded, SMART and
  scrub are clean — but do not make a fixed 30-day observation period a gate.
  Stability observation is useful evidence, not a requirement.
- **Monitoring (Q55 A):** node_exporter, smartd, ZFS pool capacity/health/scrub,
  borg job failures, `borg check` results and UPS status feed
  Prometheus/Grafana and Telegram.
- **UPS (Q56, deferred):** no UPS for the first milestone. ZFS is not more
  vulnerable to unclean shutdown than btrfs; both are copy-on-write. Btrfs
  RAID5/6 has the classic write hole; ZFS RAIDZ does not, though it has its own
  rebuild complexity. Keep `sync=standard`, never `sync=disabled`, use a mirror
  rather than RAIDZ to reduce rebuild risk, and rely on scrub, SMART and tested
  backups. Revisit a USB UPS/NUT later.
- **Management plane (Q57 A):** SSH administration from `woody` and `lenny`
  plus the LAN; NFS/SMB LAN-only, borg over the mesh, node_exporter scraped by
  Prometheus, offsite NFS read-only from the offsite mesh IP. A host firewall
  backs up the allowlist. `woody` is on the same LAN, so LAN-only administration
  would still work for it; the point of A is to avoid opening SSH to every mesh
  host.
- **N40L self-backup (Q58 A):** no host-level borg job for the N40L itself. Its
  OS and configuration are reproducible from the flake and sops; its data is on
  ZFS and in the offsite copy. Explicitly escrow host SSH keys, the Nebula
  identity and any borg/ZFS keys.
- **Home folder and fee share (Q60/Q61, corrected):** keep the Synology
  `bergmannnas/home` SMB export. Migrate it to the N40L as the `home` dataset
  and SMB export, as the last migration step. Retire the NFS fee share: it was
  an experiment that did not work out. After the N40L is stable and if there is
  headroom, additional network folders are a separate future feature. The
  earlier reading that retired the `home` export was wrong.
- **Home folder offsite (Q65 A):** the full `home` folder belongs in the
  offsite set. Its size therefore counts against the offsite disk capacity and
  the upload budget; measure it in ticket 08 before choosing the offsite disk.
- **rsyslog receiver (Q62 B):** move the rsyslog receiver itself to the N40L,
  not just the archive. It writes directly into the `rsyslog` dataset, so the
  woody-to-NFS olddir hop disappears. rsyslog ingestion is light CPU work; the
  real cost is disk I/O and retention. Configure senders with local
  disk-assisted queues so a N40L outage does not silently drop logs.
- **Baseline fleet membership (Q59 A):** the N40L is a normal fleet host:
  `system-default`, `sops`, `nebula`, `run0-admin`, `node-exporter`, `smartd`,
  `artifact-update` with the local `nixos-upgrade` fallback, plus the storage
  aspects. It must update itself without depending on woody (ADR-0000).
- **OS-swap migration (Q27/Q31 A):** copy everything needed off the Synology
  first, verify it, replace the OS, then load only the required data back. Wipe
  and reuse the existing disks unless SMART says otherwise; the old disks are
  not preserved in place.
- **Filesystem and pool (Q76 A):** **ZFS**, with a 2× 8 TB mirror now and a
  second mirror later (striped mirrors, 16 TB usable). ZFS snapshots, NFS
  exports and send/recv are part of the design. RAIDZ1 remains the capacity
  alternative but is not chosen.
- **Disk strategy (Q16 D):** pool shape deferred until the hardware inventory
  and a live price check. Mirror D (2× 8 TB now, second pair later) is the
  default; 3→4-disk RAIDZ1 is the capacity alternative. Budget is flexible,
  recertified enterprise drives are acceptable, but do not overpay. Compared in
  [04 — Disk layout and BOM](issues/04-disk-layout-bom.md).
- **Budget (Q63 D):** flexible. Choose the best value for the intended role;
  recertified enterprise drives are acceptable. No hard cap, but avoid
  overpaying for capacity that will not be used.
- **Hardware facts so far (Q64):** the N40L has all four caddies; the optical
  bay is free and is the natural home for a 2.5" boot SSD. The Synology is a
  **DS214**: 2 bays, Marvell Armada XP dual-core 1.066 GHz, 512 MB DDR3 RAM.
  The remaining inventory (RAM, BIOS, disks, SMART, used space, upload) is still
  being gathered. The DS214's 512 MB RAM makes it a questionable borg client and
  a poor NixOS target; ticket 02 must decide between a borg pull box and a raw
  rsync target.
- **DS214 role (Q68 A):** the DS214 is the offsite **raw rsync pull target**.
  It pulls read-only N40L snapshots with `rsync --link-dest`; borg repositories
  are mirrored raw, media and dumps are versioned raw. The N40L holds no offsite
  write credentials. No borg on the DS214. Borg-on-DS214 is not pursued unless a
  real benchmark proves it fits in 512 MB.
- **Optical bay / Icy Box (Q69):** use the 5.25" bay for a **single 2.5" SATA
  boot SSD**; do not buy an 8×2.5" ToughArmor cage. The N40L has six SATA ports
  total (four bays, one optical, one eSATA), so an 8-bay cage would need an HBA
  and adds power/cooling/failure points for 2.5" drives that are poor value per
  TB. A future 2×3.5" adapter in the 5.25" bay plus a 2-port HBA is the only
  expansion worth considering if six 3.5" data drives are ever needed; it is not
  part of the first build.
- **First-build shape (Q70/Q71 A):** four 3.5" bays plus one 2.5" SATA boot SSD
  in the 5.25" bay. Keep both PCIe slots free for now. The free Gen2 x16/x1 slots
  make the 8×2.5" cage technically possible, but they do not fix its economics:
  it still needs an 8-port HBA, power splitters and cooling for 2.5" drives that
  are poor value per TB and capped by 1 GbE. If six 3.5" data drives are needed
  later, the chosen expansion is a 2-port SATA HBA in the x1 slot plus a 2×3.5"
  adapter in the 5.25" bay. The 8-bay cage is rejected.
- **RAM (Q73 C):** keep the RAM currently installed; record total size, module
  part numbers and ECC status in ticket 08. Revisit 2×8 GB ECC only if the board
  has 2×4 GB and ZFS/containers need more cache, or if memtest shows problems.
- **>2 TB BIOS (Q74 A):** flash the community modded BIOS if the board is not
  already running it; do not add an HBA in the first build. Check the installed
  BIOS version first. The modded BIOS is preferred because it keeps both PCIe
  slots free; the risk is a bad flash, so use a known-good image and a USB
  recovery path.
- **Boot SSD (Q75 A):** a 240 GB-class SATA SSD in the 5.25" bay. The data pool
  is on ZFS; the boot disk only needs the OS, a few generations and logs.
- **Disk acquisition (Q72 D):** buy 8 TB CMR, avoid SMR; wait for price alerts
  rather than buying at the current elevated prices. Set alerts at ≤€25/TB for
  external CMR and ≤€20/TB for recertified enterprise; buy two matching drives
  when a threshold is hit, then burn them in. Preferred source is shucked WD
  Elements/Easystore; recertified enterprise is the fallback if stock or price
  is better. Details in
  [03 — HDD acquisition](issues/03-hdd-acquisition-germany-2026.md).
- **Woody offload:** move storage I/O and disk-bound daemons only (borg
  repos/prune/compact/check, rsyslog archive, NFS/SMB, SMART/scrub, offsite
  sync); keep artifact publisher, Immich/Paperless apps, Prometheus/Grafana,
  mosquitto and postgres backups on woody. Harmonia serving may follow later.
- **Borg endpoint (Q77 A):** clients point directly at `borg@10.0.0.9:<host>`;
  `woody` stops running `borg-server`. The N40L holds the repositories and runs
  the server-side prune/compact/check. Append-only client keys and per-host
  repository names stay the same, so the cutover is per host.
- **Harmonia (Q78 A):** keep harmonia cache serving on `woody` for the first
  milestone; revisit moving serving to the N40L only after the storage host is
  stable. The artifact publisher stays on woody too.
- **Log workloads (Q79):** the N40L runs the rsyslog receiver and archive first;
  log compression/analysis is a later workload. rsyslog stays the **system of
  record**, not the analysis layer. Existing research in
  [log analysis stacks](../../docs/wiki/concepts/log-analysis-stacks.md) and
  [log analyzer stack choice](../../docs/wiki/syntheses/log-analyzer-stack-choice.md)
  recommends a small custom analyzer plus Alertmanager/Telegram, with
  Loki/Grafana as an optional search layer. The N40L's weaker CPU makes heavy
  search stacks (Graylog/OpenSearch, ClickHouse) even less attractive. The
  analysis-tool choice is deferred to a later ticket.
- **Log collection (Q81 A):** journald remains the local producer and
  `journalctl` remains the local inspection tool; neither is the central
  collector. rsyslog is the receiver/archive on the N40L. The journal-native
  alternative, `systemd-journal-remote`, stores binary journals, has no
  long-outage buffer beyond the source journal, and covers file-only sources
  less simply. Vector/Fluent Bit are shippers, not a reason to replace rsyslog;
  syslog-ng is comparable and not worth a switch. Log analysis is a separate,
  later layer.
- **Restore drills (Q80 A):** file-level restores run on the N40L into a scratch
  dataset; service-level restores run on a disposable VM or `woody`, not on the
  storage host. This proves the archive without turning the NAS into an app host.
- **Woody self-backup (Q18 A):** yes. Woody backs up every irreplaceable
  service state and every real user's home to the N40L. Exclude reproducible
  build artifacts/caches and media that already lives on the N40L; that media
  gets the offsite copy instead. Backup coverage is considered per aspect, not
  bolted on per host.
- **Woody backup scope (Q83 B):** include the default set — host identity
  (`/etc/ssh/ssh_host_*`, `/etc/machine-id`), `/var/lib/immich`,
  `/var/lib/grafana`, the manual service secrets, `/home/jeromeb`, and the live
  `/persist/rsyslog` during the transition — **plus**
  `/var/lib/prometheus2/data`. Exclude the raw Postgres cluster, Immich caches,
  artifact-publisher output, journald, ACME and trivial system state. The
  user's metric history is in scope.
- **Aspect-wise backup code (Q83):** do not hard-code a monolithic list on
  `woody`. The existing `backup.paths` carrier in `modules/nix/backup.nix` is
  the mechanism: each feature module contributes its own paths, and
  `backup-client.nix` appends them to the auto-discovered user homes. The user
  home is already auto-discovered; it should not be added again. Implementing
  the scope means adding `config.backup.paths` to the owning aspects
  (immich, grafana, prometheus, loghost, etc.), not editing a woody-only list.
- **Manual secrets (Q84 A):** back up the Grafana SQLite; move
  `/var/lib/secrets/harmonia.secret`, `/root/.ssh/id_rsa` and
  `/etc/nixos/smb-secrets` into sops. Host identity is still backed up because
  the SSH host key is the sops age identity.
- **Woody path decisions (Q85/Q86 C/Q88 C, checked 2026-11-30):**
  `/export/feeshare` is 4.0K and empty, so it is retired with no data
  migration. `/home/donquezz` is 20G of real files (LineageOS/ROM images,
  `gapps_update`, `peerix-public`, `peerix-private`, KDE config), but it is
  **excluded from backup and offsite** by Q94 C; it stays on woody and is not
  deleted. `/var/lib/paperless` is the old SQLite tree (dates from Jul/Aug 2025,
  `db.sqlite3` 80M, logs 63M, old media 200M); it is **removed, not backed up**.
  Live Paperless uses Postgres (`database.createLocally = true` sets
  `PAPERLESS_DBENGINE=postgresql`, `PAPERLESS_DBHOST=/run/postgresql`) with
  `dataDir=/mnt/nas/paperless`; the Postgres dump plus the N40L `paperless`
  dataset cover live state. `/var/lib/borgbackup/pricklepants` is a real local
  repo owned `borg:borg`, 1.8M and active; the RNS bridge serves it, it is not a
  symlink, and `/mnt/nas/borgbackup/pricklepants` is a separate rclone FUSE path.
  Q93 A keeps it local for now, adds it to prune and the Filen copy, and moves it
  to `bullseye` later. Do not point the RNS bridge at the rclone path: borg on
  rclone FUSE is unsafe.
- **Database dump staging (Q87 B/Q89 A):** each stateful service keeps its own
  dump directory; there is no single shared staging area. A sibling
  `backup.dbPaths` option marks those directories: `backup-db` consumes it and
  runs first, while the ordinary `backup` job consumes `backup.paths` and
  excludes `dbPaths`, so dumps are not duplicated in the same repository.
- **Dump retention and permissions (Q90 A/Q91 A):** keep only the newest dump
  per database; delete older dumps after `backup-db` succeeds, and keep them if
  the borg job fails so a retry has data. Dump directories are mode `0700`,
  owned by the producing service account, readable only by that account and
  root; the borg job runs as root. The N40L repo tree stays `borg:borg` `0700`
  and keys stay `0400`. No shared `backup` group and no world/group-readable
  dump tree. Same-account processes can still read that account's dumps;
  per-process sandboxing is out of scope for this milestone.
- **Retention on `bullseye` (Q96 A):** keep the existing borg policy
  (`--keep-within 90d --keep-daily 7 --keep-weekly 4`) and keep 7 daily ZFS
  snapshots for the offsite pull. The offsite box is the long-term archive;
  shorten the N40L window later if prune/compact proves painful on its CPU.
- **Offsite layout (Q97 A):** the DS214 pulls the selected datasets — `borg`,
  `immich`, `paperless`, `home`, `rsyslog` — with raw `rsync --link-dest` from
  read-only N40L snapshots. No borg on the DS214; hardlink snapshots provide
  versions; database dumps are already inside the borg repositories. This
  supersedes the earlier “borg archives for media and dumps” wording in Q45.
- **Offsite version retention (Q98 C/Q99 A):** capacity-based on the DS214.
  Prune at 85% used, but always keep at least 7 daily + 4 weekly + 12 monthly
  `rsync --link-dest` snapshots; delete the oldest beyond that floor.
- **DS214 OS (Q100 B):** replace DSM with **minimal Debian + rsync**, not NixOS
  and not hardened DSM. Mainline Armada XP support exists
  (`armada-xp-synology-ds214.dtb`); community reports Debian installs with
  kernel 5.13.8+. Risks are the Synology bootloader/serial console, fan/disk
  monitoring and kernel updates.
- **DS214 port staging (Q101 A):** do the port after the N40L is built and the
  data has been copied off. Install Debian, keep a tested DSM recovery path,
  prove a real `rsync --link-dest` pull, reboot it, and pull the power once
  before moving it offsite. If the port fails, fall back to hardened DSM as a raw
  `rsync` target; do not buy a separate offsite x86 box.
- **Borg repository migration (Q102 A):** raw-copy the existing repositories to
  the N40L, stop writes during the copy, verify with `borg check`, then switch
  clients one host at a time. Keep the old Synology copy read-only until every
  client is verified. Borg 1.4.5 has no `borg transfer`, so this is a raw repo
  copy, not an archive transfer.
- **Offsite transport (Q103 A):** the DS214 joins Nebula as a normal member with
  a static mesh IP, `10.0.0.12`. The N40L exports read-only NFS only to that IP.
  Debian has an `armhf` Nebula package, and the lighthouses handle NAT traversal.
  Keep the transport replaceable for the later borg-over-RNS work.
- **Cutover style (Q104 A):** per dataset, stop the writer for the final delta,
  switch, verify and resume. Borg stops the server/clients; Immich and Paperless
  stop the apps; home takes a brief SMB outage; rsyslog can run live.
- **ZFS dataset properties (Q105 A):** `ashift=12`, `compression=lz4`,
  `atime=off`, `xattr=sa`, `acltype=posixacl`; `recordsize=1M` for `borg` and
  `immich`, `128K` for `paperless`, `home` and `rsyslog`; no hard dataset quotas
  initially, pool capacity alerts at 80% and 90%, and 7 daily snapshots.
- **Offsite remote reboot (Q106 C):** rely on the relatives to power-cycle the
  DS214 if it hangs. Wake-on-LAN does not help: the magic packet is a Layer-2
  Ethernet broadcast and does not cross Nebula/WAN. It would only work if an
  always-on device on the relatives' LAN sent it, which is the same extra-host
  failure surface as the smart plug. The DS214's WOL support is therefore not a
  remote recovery mechanism. No smart plug and no extra local controller.
- **Offsite capacity (Q107 A):** measure the DS214 volume/used space and the
  size of the offsite set before buying disks. Reuse the existing DS214 disks if
  SMART is clean and capacity fits; otherwise buy 2×8 TB.
- **Offsite capacity fallback (Q108 A):** if the set is between 8 and 16 TB, buy
  2×16 TB for the DS214; the volume limit is 16 TB and 16 TB drives are on the
  compatibility list. If it exceeds 16 TB, reduce the offsite scope or use
  Filen/cloud for overflow; do not silently drop media.
- **Milestone acceptance (Q110 A):** the migration is done when every borg
  client points at `bullseye` and `borg check` passes; rsyslog receives there;
  Immich and Paperless data live on the N40L and the apps are healthy; the home
  SMB share is on the N40L; the offsite seed is verified; SMART and scrub are
  clean; alerts fire; and one restore drill has passed.
- **Host firewall/export allowlist (Q109 A):** SSH and borg share `42069` from
  the LAN plus the known borg client mesh IPs; there is no port `22` for borg
  (`22` is endlessh). NFS `2049` is open to the LAN plus **only** `10.0.0.12`,
  the DS214 — a single-host rule, not the whole mesh. SMB `445` is LAN-only;
  node_exporter `9100` is scraped from `woody`; rsyslog `514` is open to the LAN
  and mesh. The borg user remains constrained by the forced append-only
  `borg serve` command.
- **Implementation gaps (Q15):** deferred. Do not open the gap task tickets
  until the hardware is in hand and ticket 08 is filled in. The task tickets
  09–19 are the planned build/rollout, not the deferred gap tickets.

## Open inputs

These are facts, not design decisions; the architecture is fixed by the spec:

- Ticket 08 hardware/site facts: N40L RAM size/part numbers/ECC, BIOS
  version/modded status, disk and caddy state, POST/PSU, DS214 DSM/capacity/used
  space/disks/SMART, site wiring/UPS/FRITZ!Box/guest connectivity, relatives'
  upload/power/router.
- Measured size of the offsite set and DS214 free capacity; choose 2×8 TB or
  2×16 TB accordingly.
- Final disk model and purchase timing when the price alerts hit.
- Offsite upload budget and initial-seed window.
- UID/GID parity for `immich` and `paperless`; exact LAN IPs for `woody` and
  `lenny`.
- Sops key material and escrow for host identity, Nebula and borg keys.
- DS214 Debian port result; fallback is hardened DSM plus `rsync` over SSH.

## Implementation tasks

The implementation-ready spec is [spec.md](spec.md). Task tickets 09–19 carry
the build and rollout; ticket 08 remains the hardware/site fact gate. The design
tickets 02, 04, 05 and 07 are closed against the spec.

## Out of scope

- N40L as a Nix builder, binary-cache mirror (as a primary role), VM host,
  game server or media transcoder.
- Public-facing services on the N40L.
- Moving `woody`'s CPU-heavy applications (Immich/Paperless/Prometheus) to the
  N40L.
- Reusing the Synology's disks if the Synology itself moves offsite.
