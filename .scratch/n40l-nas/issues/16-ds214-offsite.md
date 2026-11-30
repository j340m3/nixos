# 16 — DS214 offsite target

Type: task
Status: open
Blocked by: 10, 15

## Goal

Turn the DS214 into the offsite raw `rsync --link-dest` target, with a tested
Debian install and a verified local seed.

## Work

1. Measure the DS214 volume/used space and the offsite set (`borg`, `immich`,
   `paperless`, `home`, `rsyslog`). Reuse SMART-clean disks if capacity fits;
   otherwise buy 2×8 TB or 2×16 TB as required (8–16 TB → 2×16 TB).
2. Install minimal Debian armhf with kernel 5.13.8+ and the
   `armada-xp-synology-ds214.dtb` device tree. Use `mdadm` RAID1 + ext4.
   Keep a tested DSM recovery path and serial-console notes.
3. Install `rsync`, `nfs-common`, `openssh-server` and the armhf Nebula package.
   Join Nebula as `10.0.0.12`.
4. Mount the N40L read-only export at `/mnt/bullseye` (NFSv4.2).
5. Implement the pull for each dataset:

   ```sh
   rsync -aH --delete --numeric-ids \
     --link-dest="/srv/offsite/$dataset/$previous" \
     "/mnt/bullseye/$dataset/.zfs/snapshot/$snap/" \
     "/srv/offsite/$dataset/$new/"
   ```

6. Implement capacity-based retention: prune at 85% used, but keep at least
   7 daily + 4 weekly + 12 monthly snapshots.
7. Seed locally over the LAN, verify the copy, then move the DS214 offsite and
   switch to incremental pulls.
8. Prove the port: a real pull, a reboot, and a power-cycle test before moving.
   If Debian fails, fall back to hardened DSM as a raw `rsync` target.
9. Document the relatives' power-cycle procedure. No smart plug and no WOL.

## Acceptance

- A complete offsite snapshot exists for all five datasets.
- A file can be restored from the DS214.
- The DS214 survives a reboot and a power-cycle.
- Incremental pulls work over Nebula after the move.
- Retention keeps the floor and stops at the capacity threshold.
- No borg or offsite write credential exists on `bullseye`.

## References

- Spec §7.
- Ticket 02 (DS214 target), ticket 05 (network/offsite), ticket 08 (capacity).
