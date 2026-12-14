# rclone FUSE mount factory: the option base shared by every fleet rclone
# mount (NAS/SFTP mounts on woody + the filen mounts on nextcloud, postgres
# backup and the jeromeb user aspect), plus a family block for the SFTP/NAS
# mounts (`sftpShellPath` set) and a tuning profile for the filen mounts
# (`profile`). Consumers pass their per-mount deltas as `options`, appended
# verbatim and therefore winning over both blocks — commented-out option
# strings travel with the deltas where they document tried-and-rejected
# values.
#
# The rendered Options= set is unchanged by this refactor for every consumer
# that does not pass `profile`/`cacheMode`; only the order inside the option
# list moves (mount options are order-independent, and pflag keeps the last
# occurrence of a repeated flag — which is why per-mount deltas appended here
# win, and why a mount must never emit two `vfs-cache-mode` entries: use
# `cacheMode` instead).
{ inputs, lib, ... }: {
  flake.lib.rcloneMount =
    {
      device, # remote:path passed to rclone, e.g. "immich:immich"
      configPath, # value of config= (rclone connection profile)
      # Set for the NAS/SFTP family (adds their tuning block). This is
      # rclone's --sftp-path-override: the *shell* path used for checksum
      # commands, NOT the mount root. The data path is `device`; putting the
      # intended directory only here leaves the mount on the remote's default
      # path (2026-11-27: the immich and borg mounts shared a root for weeks
      # because of exactly that).
      sftpShellPath ? null, # e.g. "/volume1/borgbackup/paperless"
      profile ? null, # "filen-service" | "filen-user"; filen backend tuning
      cacheMode ? "full", # vfs-cache-mode; "writes" keeps read-only opens uncached
      uid ? null, # FUSE uid (toString'd); null for root mounts
      gid ? null, # FUSE gid, inserted verbatim (group name or numeric)
      options ? [ ],
    }:
    let
      # Filen bills every operation in 1 MiB HTTP round-trips and resolves
      # one dir-content request per path segment, so metadata caching is the
      # dominant lever for small-file latency. All filen mounts are
      # single-writer, which is what makes the 1h dir cache safe.
      filenProfiles = {
        filen-service = [
          "dir-cache-time=1h" # fewer per-segment dir-content requests
          "attr-timeout=30s" # fewer Getattr/FindFile on uncached files
          "vfs-write-back=30s" # bound the unuploaded-data window
          "vfs-cache-max-age=24h"
          "vfs-cache-min-free-space=2G"
          "transfers=8" # concurrent writeback uploads (files), not reads
        ];
        filen-user = [
          # Desktop mount, other clients may touch the same tree: keep the
          # directory cache at its 5m default and only relax stat caching.
          "attr-timeout=5s"
          "vfs-cache-min-free-space=2G"
          "transfers=8"
        ];
      };
    in
    {
      inherit device;
      fsType = "rclone";
      options =
        assert lib.assertMsg (
          sftpShellPath == null || profile == null
        ) "rcloneMount: sftpShellPath and profile are mutually exclusive";
        [
          "nodev"
          "allow_other"
          "args2env"
          "cache_dir=/var/cache/rclone"
          "vfs-cache-mode=${cacheMode}"
          "x-systemd.requires=network-online.target"
          "x-systemd.after=network-online.target"
        ]
        ++ lib.optionals (sftpShellPath != null) [
          "noauto"
          "x-systemd.automount"
          "dir-cache-time=24h"
          "sftp-path-override=${sftpShellPath}"
          "vfs-fast-fingerprint"
          "vfs-cache-min-free-space=10G"
          "vfs-cache-max-age=24h"
          "vfs-read-chunk-size=32M"
          "vfs-read-chunk-size-limit=1G"
          "vfs-cache-poll-interval=30s"
          "log-level=INFO"
        ]
        ++ lib.optionals (profile != null) (
          filenProfiles.${profile} or (throw "rcloneMount: unknown profile ${profile}")
        )
        ++ [ "config=${configPath}" ]
        ++ lib.optionals (uid != null) [
          "uid=${toString uid}"
          "gid=${gid}"
        ]
        ++ options;
    };
}
