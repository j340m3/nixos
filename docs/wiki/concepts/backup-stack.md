# Backup stack — borg server, client jobs, postgres dumps, off-site

`status: current (researched 2026-10-17)`

Consumers: `sources/nixpkgs-borgbackup-module.md`,
`sources/nixpkgs-postgresqlbackup-module.md`.

## Woody = borg append-only receive server

`modules/borg-server.nix` (imported only by woody,
`woody/default.nix:33`) defines `services.borgbackup.repos` — four receive
repos, **all keys `authorizedKeysAppendOnly`** (clients can only append; pruning
is not possible from the client with those keys):

| repo | path (woody FS) | client key |
|---|---|---|
| `matrix` | `/var/lib/borgbackup/matrix` | inline ed25519 pub "…MtRx mtrx" |
| `minetest` | `/var/lib/borgbackup/minetest` | "…KedDlntI lnti" |
| `minecraft-bedrock` | `/var/lib/borgbackup/minecraft-bedrock` | "…kPoPN8LYpAH jessie" |
| `pricklepants` | `/var/lib/borgbackup/pricklepants` | read from `secrets/common/ssh/pricklepants/borg:pricklepants.pub` |

- Module comments show `nextcloud`/`vaultwarden` repos exist but disabled.
- Mechanism (from the nixpkgs module): each key becomes a **forced command**
  `command="cd <path> && borg serve --restrict-to-repository . --append-only",restrict <key>`,
  so clients target `borg@10.0.0.3:.` and the authorized path decides the repo.
  The docs/superpowers secrets-design goal (ops spec 2026-10-05) is to replace
  the inline strings with committed `secrets/common/ssh/<client>/borg:<repo>.pub`
  files — only the pricklepants repo is converted so far.
- Nobody backs woody itself into a woody repo besides these (a `woody` repo
  entry was planned in the 2026-10-05 plan, not present).

## Client jobs (`services.borgbackup.jobs.*`)

| job (host) | paths | when | notes |
|---|---|---|---|
| `minetest` (pricklepants, `modules/minetest.nix`) | `/var/lib/minetest/.minetest` | daily | pre/postHook stop & start minetest-server around the run; `compression auto,lzma`; `BORG_RSH` with sops key `borg/luanti` |
| `minecraft-bedrock` (jessie, `modules/minecraft-bedrock.nix` :105) | `/nix/persist/minecraft/klassenserver`, `…/emeliebjorn` | 02:30 daily | stops/starts **all podman containers** around it |
| `minecraft-java` rides the bedrock job (`modules/minecraft-java.nix:47`) | adds `/nix/persist/minecraft/java` | same timer | stops/starts minecraft-server-java |
| `pricklepants` (`pricklepants/default.nix:232`) | `/etc`, `/var/lib/vaultwarden` | daily | sops key with `… or "/dev/null"` fallback |
| `matrix` | — | — | no client in the fleet; client will live on the (commented-out) matrix node / external host ("mtrx") |

All jobs: `encryption.mode = "none"`, `repo = "borg@${constants.host.woody.ip}:."`
(pricklepants hard-codes `10.0.0.3`), daily-ish `startAt`, and all get
`systemd.services."borgbackup-job-<name>".onFailure = [ "notify-telegram@%i" ]`
(guarded via `mkIf config.systemd.services."notify-telegram@".enable`) —
**backup failures propagate to telegram**, the alerting channel of this fleet.
No `prune.keep` in any job (append-only repos make client-side pruning moot;
storage on woody grows until manually pruned with a full-write key).

> RESOLVED 2026-10-18 (was: unbounded growth): `modules/borg-server.nix` now runs
> `systemd.services.borg-prune` — for each repo under `/var/lib/borgbackup/*`:
> `borg prune --keep-within 90d --keep-daily 7 --keep-weekly 4` + `borg compact`,
> weekly Sunday 03:30 (`Persistent = true`). Implemented as a direct service because
> nixpkgs `services.borgbackup.jobs` asserts exactly one of `paths`/`dumpCommand`
> (no prune-only job; a satisfying dummy backup would create junk archives).
> Eval-verified on woody. Activation needs a woody deploy.
>
> RESOLVED 2026-10-18 (quota ceiling): every repo additionally has
> `quota = "50G"` (`--storage-quota`, ADR-0012) — borg serve refuses new
> writes at the ceiling, so a broken prune turns into "client job failed"
> → `onFailure` → Telegram instead of silent NAS growth.

## postgresBackup (`modules/common/postgresBackup.nix`)

- `services.postgresqlBackup.enable = true; location =
  /mnt/filen/services/postgres/backups/${hostName}` → **Filen cloud drive**
  mounted via rclone (`fileSystems."/mnt/filen/services/postgres"`: `filen:services/postgres`,
  automount, uid=postgres, vfs-cache 2G min-free, sops ini `filen/postgres.conf`).
- Module defaults apply: daily `startAt = "*-*-* 01:15:00"`, gzip level 6,
  umask 0077, rotating `<db>.sql.gz` ↔ `<db>.prev.gz` with an atomic
  `mv` of the `.in-progress` dump on success (dump breaks → previous dump stays).
- Pulled in transitively by `modules/immich.nix` (woody → Immich DB) and
  `modules/nextcloud.nix` (imported by mrpotatohead, and — leftover — by buzz).
  These are the **app-DB dumps backed up off-host**; `backupAll` default stays on
  (dumps all DBs as `all.sql.gz`).

## App-level backups beyond borg (media files are born remote)

- woody points immich/paperless **directly at the NAS with rclone FUSE mounts**
  (`/mnt/nas/immich` → `immich:immich` → Synology `/volume1/borgbackup/immich`;
  `/mnt/nas/paperless` → `/volume1/borgbackup/paperless`): there is no separate
  "backup job" for media — the data is written to the Synology in the first
  place, plus the DB dump above (immich-server ordered after the mount unit).
- woody rsyslog olddir `/mnt/nas/rsyslog` mounted the same way.
  `sftp-path-override=/volume1/borgbackup/<name>` on each of these mounts is the
  Synology real path behind the virtualized path.
- `services.paperless` `database.createLocally = true` — but no
  postgresBackup import in paperless.nix, so paperless DB (Postgres? — it's
  postgres by default in the NixOS module) is **covered by woody's default
  postgresBackup only if a postgresBackup import exists**; it does not on
  woody except via immich.nix — check: woody imports both immich and paperless
  modules, both into the same host. The postgresBackup module is imported once
  through immich.nix ⇒ woody backs up (all) DBs incl. paperless'.

## NFS + off-site story

- `modules/nfs-fee.nix` (woody): NFS export `/export/feeshare` to the LAN
  `192.168.178.0/24`, NFSv3+4.{0,1,2}, udp, fixed ports 111/2049/4000-4002/20048,
  crossmnt, root_squash — a home-LAN share, **not** a backup write target for
  the fleet's host configurations.
- Off-site: nothing goes to the VPSes; everything lands on
  (a) woody borg repos (mesh over nebula 10.0.0.3) and (b) upstream strorage on
  the Synology `bergmannnas.fritz.box` (rclone SFTP for media + rsyslog) and
  (c) Filen cloud for postgres dumps. Single-points: woody disk and the Synology
  are both in the house; only postgres dumps are cloud-off-site.
- Between-host restore path: client job → `nixos-option`?
  - Because repos are append-only, **restore needs a full-access key** at woody
    (or run reads as root on woody's FS) — append-only keys can read.
