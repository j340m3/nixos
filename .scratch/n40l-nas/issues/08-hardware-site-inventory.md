# 08 — Hardware and site inventory

Type: task
Status: open
Blocked by:

## Question

Gather the facts the decisions depend on.

N40L: installed RAM, BIOS version/date and whether it has the >2 TB mod, drive
caddies, any disks, POST/fan/PSU condition, PCIe cards, and the optical-bay
mounting.

Synology: exact model number, DSM version, capacity and used space, disk models
and SMART health, services in use, SSH/rsync/Docker/Entware availability, and
the current exposure surface (QuickConnect, UPnP, port forwarding, admin UI,
SMB/NFS, accounts, 2FA). Break used space down into borg repos, rsyslog, Immich
originals vs derivatives, Paperless originals vs derivatives, and home share,
so the offsite capacity and upload budget can be sized.

Sites: can the N40L be wired at home? Is there a UPS? What is the exact
FRITZ!Box model and firmware, and how do guests connect (guest Wi-Fi only, or
wired guest port)? Does the router support tagged VLANs, a dedicated guest LAN
port, or only FRITZ!OS guest isolation? At the relatives: power, internet
upload, router/VPN capability, someone who can reboot, and whether a small
travel router would be acceptable.

Budget: the maximum comfortable spend for disks, RAM, HBA and UPS.

## Facts so far

- Budget: flexible (Q63 D). No hard cap; prefer value, recertified enterprise
  drives acceptable.
- N40L: all four 3.5" caddies present. The optical bay is a **full-height
  5.25" bay**, not a slim ODD bay; candidate for a 2.5" boot SSD. The board has
  five internal SATA ports (four bays plus the optical port) and one rear eSATA
  port, six total. It also has one PCIe Gen2 x16 slot and one Gen2 x1 slot, both
  free on the bare machine. An 8-bay 2.5" cage would need an HBA; a 2×3.5"
  adapter plus a 2-port HBA is the only plausible six-drive expansion.
- First-build shape (Q70/Q71 A): four 3.5" bays plus one 2.5" SATA boot SSD in
  the 5.25" bay. Both PCIe slots stay free; the 8×2.5" cage is rejected. The
  future six-drive option is a 2-port HBA in the x1 slot plus a 2×3.5" adapter.
- RAM (Q73 C): keep whatever is installed. Record total size, module part
  numbers, ECC/non-ECC and memtest result; revisit 2×8 GB only if needed later.
- BIOS (Q74 A): record the installed version/date and whether it is the
  community modded BIOS. The owner intends to flash the modded BIOS if it is not
  already done; note the recovery method and any USB preparation.
- Disks (Q72 D): no drives purchased yet; waiting for price alerts. Boot SSD is
  a 240 GB-class SATA drive (Q75 A).
- Synology: **DS214** (2-bay, Marvell Armada XP dual-core 1.066 GHz, 512 MB DDR3
  RAM). OS decision Q100 B: replace DSM with minimal Debian + rsync; mainline
  Armada XP support uses `armada-xp-synology-ds214.dtb`; keep a DSM recovery path
  during staging. Port timing Q101 A: after the N40L is built and the data is
  copied off; prove a real rsync pull, reboot and one power-cut test before
  moving it offsite. Remote reboot Q106 C: rely on the relatives; WOL is a
  Layer-2 broadcast and does not cross Nebula/WAN, so it is not a remote
  recovery mechanism. Offsite capacity Q107/Q108: measure the DS214 volume/used
  space and the offsite set; reuse SMART-clean disks if they fit, otherwise
  2×8 TB, or 2×16 TB if the set is between 8 and 16 TB. Firewall Q109 A: SSH/
  borg `42069` from LAN + known client mesh IPs, NFS `2049` from LAN + only
  `10.0.0.12`, SMB `445` LAN-only, node_exporter `9100` from `woody`, rsyslog
  `514` LAN + mesh, no borg on `22`. Remaining DSM/disk/used-space details still
  being gathered.
- Still needed: N40L installed RAM, BIOS version/date and >2 TB support, any
  existing disks and SMART, POST/fan/PSU condition, PCIe cards; DS214 DSM
  version, capacity/used space, disk models/SMART, services, SSH/rsync/Docker/
  Entware, exposure surface, and the used-space breakdown; site wiring, UPS,
  FRITZ!Box model/firmware and guest connectivity; relatives' power, upload,
  router/VPN and reboot access.

## Host checks (Q86 C / Q88 C / Q93–Q95)

Resolved on `woody`, 2026-11-30:

- `/home/donquezz` — 20G of real files, but **excluded from backup/offsite**
  (Q94 C); it stays on the host.
- `/export/feeshare` — 4.0K, empty; **retired**.
- `/var/lib/paperless` — old SQLite tree from Jul/Aug 2025; **remove, do not
  back up** (Q95). Live Paperless uses Postgres via
  `database.createLocally = true` and `dataDir=/mnt/nas/paperless`.
- `/var/lib/borgbackup/pricklepants` — real local repo, `borg:borg`, 1.8M,
  active; the RNS bridge serves it. **Keep local for now, add prune/Filen
  coverage, move to `bullseye` later** (Q93 A). Do not use the rclone NAS path
  for the RNS bridge.
