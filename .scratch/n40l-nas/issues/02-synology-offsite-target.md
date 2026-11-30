# 02 — Synology as offsite target

Type: research
Status: resolved
Blocked by: 08

## Question

Can the existing Synology safely serve as the offsite copy at the relatives'
site, and with how little Synology-side software?

Determine: DSM/model constraints, SSH/SFTP/rsync/Hyper Backup/Docker/Entware
availability, VPN options (WireGuard, Tailscale, OpenVPN, reverse SSH tunnel,
or a small travel router), hardening (key-only access, non-admin user, no
public DSM, firewall/VLAN, updates, monitoring), initial seeding and incremental
sync, upload-bandwidth math, power and remote-reboot reality.

Prefer a design where the N40L runs the backup tool (e.g. restic or rclone
crypt over SFTP) and the Synology only stores encrypted blobs. If the DSM is
too old or too exposed, say so and recommend a fallback.

Also assess replacing DSM with a supported Linux/NixOS/TrueNAS/OpenMediaVault
image on this specific Synology model: bootloader/DOM/serial-console access,
mainline kernel support, fan/disk-backplane drivers, rollback, and the real
effort. This is now the **preferred path if the model is supported**, not just a
contingency: the owner does not accept EOL DSM long-term while the NAS shares a
home LAN with guest devices, and is willing to do the port. Preferred
replacement is NixOS; fallback is minimal Debian + ZFS. The exact model from
ticket 08 is a prerequisite. Do **not** propose buying a separate offsite x86
box; if the model is unsupported, recommend hardening + isolation until the
hardware dies, then revisit replacement.

If the replacement runs NixOS/Debian, it should run a **borg server** so the
fleet keeps one backup tool and one restore procedure. Restic over SFTP is only
the fallback for a Synology that remains on DSM and cannot run borg.

## Known model: DS214

**Decision update (Q100 B):** the OS choice is now **minimal Debian + rsync**,
not NixOS and not a borg server. The DS214 is the raw `rsync --link-dest` pull
target from read-only N40L snapshots (Q97 A). This supersedes the NixOS /
borg-server preference above; the remaining research is the concrete Debian port
and its risks.

**Port staging (Q101 A):** install Debian only after the N40L is built and the
data has been copied off. Keep a tested DSM recovery path, prove a real
`rsync --link-dest` pull, reboot, and pull the power once before moving the
DS214 offsite. If the port fails, fall back to hardened DSM as a raw `rsync`
target; do not buy a separate offsite x86 box.

**Capacity plan (Q107 A/Q108 A):** measure the DS214 volume/used space and the
offsite set before buying disks. Reuse the existing disks if SMART is clean and
capacity fits; otherwise buy 2×8 TB. If the set is between 8 and 16 TB, buy
2×16 TB (the volume limit is 16 TB); if it exceeds 16 TB, reduce the offsite
scope or use Filen/cloud for overflow.

The Synology is a **DS214**, not a DS214+ or DS214play: 2 bays, Marvell Armada XP
dual-core 1.066 GHz, 512 MB DDR3 RAM, 1 GB Ethernet. This is the non-plus model
with no Docker support and very little RAM.

Implications to test:

- **NixOS is probably impractical.** The Synology bootloader and 512 MB RAM make
  a NixOS port a poor bet; Debian on Armada XP is possible but fiddly (custom
  kernel/mkimage, peripheral issues). Do not assume the preferred NixOS path is
  viable until a concrete port is demonstrated.
- **Borg on 512 MB may be marginal.** `borg create` and especially `borg prune`
  are memory-hungry relative to this box. Benchmark with the real repository
  size before choosing it as the offsite pull client.
- **Raw rsync target is the fallback.** If borg is too heavy, the DS214 can pull
  read-only N40L snapshots with `rsync --link-dest` and keep hardlink-versioned
  copies. This still avoids trusting the N40L with offsite write credentials,
  but it does not provide borg's encryption/append-only semantics; the security
  trade-off must be stated.
- **DSM hardening is the other fallback.** If neither a port nor a pull client
  is practical, keep DSM isolated, key-only SSH/SFTP where available, no public
  DSM, and use it only as a storage target until it dies.

If restic is considered, record that append-only is possible only via
`rest-server --append-only` (or `rclone serve restic`), not plain SFTP, and that
restic's append-only mode has a retention-integrity caveat: a compromised client
can plant backdated snapshots that a trusted prune may later use to evict real
ones. Borg's native append-only is preferred for this reason.

Evaluate the offsite direction separately from the host-to-N40L jobs:
**push** (N40L writes to the offsite borg server; simpler, but the N40L holds
the offsite write key) versus **pull** (offsite initiates and writes its own
repo; the N40L holds no offsite credentials, but the offsite needs read access
to the N40L and more scheduling/complexity). A pull model protects
confidentiality and deletion better against a compromised N40L; it is not worth
converting every host-to-N40L backup to pull. If pull is chosen, specify the
source access method (borg transfer from a read-only source, or a read-only
export of the data), the destination key location, and a retention policy that
does not trust source-controlled timestamps.

## Answer

The DS214 is the offsite raw `rsync --link-dest` target, not a borg client. It
runs minimal Debian armhf (kernel 5.13.8+, `armada-xp-synology-ds214.dtb`),
joins Nebula as `10.0.0.12`, mounts the N40L read-only NFS export, and pulls
`borg`, `immich`, `paperless`, `home` and `rsyslog` from visible ZFS snapshots.
No borg and no offsite write credential on the N40L. Retention is capacity-based
at 85% with a floor of 7 daily + 4 weekly + 12 monthly hardlink snapshots. Seed
locally before moving; fall back to hardened DSM plus `rsync` over SSH if the
Debian port fails. Capacity is measured in ticket 08; 2×16 TB if the set is
8–16 TB. See [spec.md](../spec.md) §7 and tickets 16/19.
