# 10 — Storage bring-up

Type: task
Status: open
Blocked by: 09

## Goal

Turn the N40L's two 8 TB drives and boot SSD into the `nas` ZFS pool and the
five datasets from the spec.

## Work

1. Check the installed BIOS version; flash the community modded BIOS if needed,
   with a known-good image and a USB recovery path. Set AHCI and the correct
   boot order.
2. Burn in both data drives: `smartctl -x`, `smartctl -t long`,
   `badblocks -wsv`; reject any drive with a SMART or badblocks failure.
3. Create the pool:

   ```sh
   zpool create -o ashift=12 \
     -O compression=lz4 -O atime=off -O xattr=sa -O acltype=posixacl \
     nas mirror /dev/disk/by-id/ata-DISK1 /dev/disk/by-id/ata-DISK2
   ```

4. Create the datasets and mountpoints:

   | Dataset | Mountpoint | recordsize |
   |---|---|---|
   | `nas/borg` | `/srv/nas/borg` | 1M |
   | `nas/immich` | `/srv/nas/immich` | 1M |
   | `nas/paperless` | `/srv/nas/paperless` | 128K |
   | `nas/rsyslog` | `/srv/nas/rsyslog` | 128K |
   | `nas/home` | `/srv/nas/home` | 128K |

   Set `snapdir=visible` on every dataset for the offsite NFS client. Do not set
   hard quotas.
5. Set `zfs.zfs_arc_max=4294967296` (4 GiB) in the host config. Revisit only if
   the inventory shows 16 GB and the host is stable.
6. Add a daily recursive snapshot after the borg jobs
   (`zfs snapshot -r nas@daily-$(date +%F)`), keep 7, destroy older ones.
7. Enable monthly `zpool scrub nas` and monthly long SMART tests.
8. Add capacity alerts at 80% and 90%.

## Acceptance

- `zpool status` shows a healthy two-disk mirror, no errors.
- A full scrub completes clean.
- All five datasets are mounted at the specified paths with the specified
  recordsize and `snapdir=visible`.
- Daily snapshots appear and older ones are pruned.
- ARC is capped; the host is stable under a backup-sized write.

## References

- Spec §4.
- Ticket 04 (ZFS properties, Q105 A).
