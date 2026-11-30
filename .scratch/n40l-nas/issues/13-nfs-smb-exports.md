# 13 — NFS and SMB exports

Type: task
Status: open
Blocked by: 10

## Goal

Expose the N40L datasets to the home LAN with the right ownership, and make the
home share available over SMB.

## Work

1. Create `immich` and `paperless` users/groups on `bullseye` with the same
   UID/GID as on `woody`.
2. NFSv4.2 exports:
   - `/srv/nas/immich` read-write to the home LAN (`192.168.178.0/24`) for
     `woody`;
   - `/srv/nas/paperless` read-write to the home LAN for `woody`;
   - `/srv/nas` read-only to `10.0.0.12` only, with `no_root_squash` and
     `crossmnt` for the offsite pull.
   Use `sync`, `no_subtree_check`, `root_squash` for the LAN exports.
3. Configure SMB `home` from `/srv/nas/home`, LAN only, no guest access,
   SMB2/3 minimum. Move the credentials currently in `/etc/nixos/smb-secrets`
   into sops.
4. Replace the rclone mounts on `woody` with NFS mounts at `/mnt/nas/immich`
   and `/mnt/nas/paperless` (`_netdev,nofail`, `x-systemd.automount`,
   `vers=4.2`, `hard`).
5. Switch `woody` and `lenny` from `//bergmannnas/home` to `//bullseye/home`.
6. Retire the NFS fee share; it was empty and is not migrated.

## Acceptance

- `woody` can read/write `/mnt/nas/immich` and `/mnt/nas/paperless` over NFS.
- `woody` and `lenny` can read/write the SMB `home` share.
- No guest access; SMB1 is disabled.
- NFS is not reachable from the mesh except `10.0.0.12`.
- UID/GID ownership is preserved for Immich and Paperless files.

## References

- Spec §5.3, §5.4, §8 phases 3–5.
- Ticket 07 (data placement).
