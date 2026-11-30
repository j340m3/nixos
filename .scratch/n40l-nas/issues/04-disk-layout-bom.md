# 04 — Disk layout and BOM

Type: grilling
Status: resolved
Blocked by: 01, 03

## Question

Choose the pool and the shopping list.

- 2× 8 TB mirror now, second mirror later, versus 4× 8 TB RAIDZ1.
- RAIDZ upgrade path: OpenZFS 2.3+ (pinned 2.4.4) supports starting with a
  3-disk RAIDZ1 and expanding it to a fourth disk. Compare that with buying four
  disks at once and with the two-mirror path (striped mirrors, not RAIDZ). Note
  the reflow cost on the N40L, that RAIDZ level cannot be changed by expansion,
  and that added disks cannot be removed.
- ZFS versus btrfs/mdadm; boot SSD in the optical bay; RAM 8 GB versus 16 GB.
- Modded BIOS versus PCIe SATA/HBA for >2 TB; caddies and power.
- UPS/NUT: buy or skip; graceful shutdown of the LAN.
- At-rest encryption: ZFS encryption, or encryption only on the offsite copy.

Owner position: defer the final shape until the hardware inventory and a live
price check (Q16 D); budget is flexible but value-sensitive, and recertified
enterprise drives are acceptable. Record the reasoning, the BOM, and the
acceptance criteria for the pool.

Optical-bay decision (Q69): use the 5.25" bay for a single 2.5" SATA boot SSD.
Do not buy an 8×2.5" ToughArmor cage: the N40L has five internal SATA ports plus
one eSATA, so eight 2.5" drives need an HBA and add power/cooling/failure points
for drives that are poor value per TB. If six 3.5" data drives are ever needed,
a 2×3.5" adapter in the 5.25" bay plus a 2-port HBA is the expansion to
consider; it is not part of the first build.

First-build shape (Q70/Q71 A): four 3.5" bays plus one 2.5" SATA boot SSD in the
5.25" bay. Keep both PCIe slots free for now. The Gen2 x16/x1 slots make the
8×2.5" cage technically possible but do not make it worthwhile; it still needs
an 8-port HBA, power splitters and cooling for drives that are capped by 1 GbE.
The future six-drive expansion is a 2-port SATA HBA in the x1 slot plus a
2×3.5" adapter in the 5.25" bay, not the 8-bay cage.

Recorded BOM decisions:

- **Filesystem and pool topology (Q76 A):** ZFS, 2× 8 TB mirror now, second
  mirror later. RAIDZ1 remains the capacity alternative but is not chosen; the
  mirror avoids a slow RAIDZ rebuild on this CPU.
- **Disk class/source (Q72 D):** wait for price alerts instead of buying at
  current elevated prices. 8 TB CMR only; avoid the Seagate `ST8000DM004` (SMR).
  Preferred source is shucked WD Elements/Easystore; recertified enterprise is
  the fallback. Alerts at ≤€25/TB external CMR and ≤€20/TB recertified; buy two
  matching drives when a threshold hits, then burn them in.
- **RAM (Q73 C):** keep the installed RAM; record size, part numbers and ECC
  status in ticket 08. Revisit 2×8 GB ECC only if needed after the inventory.
- **>2 TB BIOS (Q74 A):** flash the community modded BIOS if the board is not
  already running it; no HBA in the first build. Check the current version first
  and keep a USB recovery path.
- **Boot SSD (Q75 A):** 240 GB-class SATA SSD in the 5.25" bay.
- **ZFS dataset properties (Q105 A):** `ashift=12`, `compression=lz4`,
  `atime=off`, `xattr=sa`, `acltype=posixacl`; `recordsize=1M` for `borg` and
  `immich`, `128K` for `paperless`, `home` and `rsyslog`; no hard dataset quotas
  initially, pool capacity alerts at 80% and 90%, and 7 daily snapshots.

The exact drive model and purchase timing wait for alerts; the BOM is a
strategy, not a fixed shopping list. The ZFS/mirror decision is locked (Q76 A),
as are the dataset properties (Q105 A).

## Answer

ZFS 2×8 TB mirror now, second mirror later; 240 GB boot SSD; modded BIOS; no
HBA; current RAM; Q105 properties. The exact drive model and purchase timing
wait for price alerts (≤€25/TB external CMR, ≤€20/TB recertified). See
[spec.md](../spec.md) §2/§4 and tickets 10/11.
