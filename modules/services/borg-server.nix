{
  flake.modules.nixos.borg-server =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # Explicit allowlist for the units that walk the backup tree. The NAS
      # mount root is shared with Immich media (see the woody mount comments),
      # so a glob like /mnt/nas/borgbackup/* would feed Immich directories to
      # `borg prune` and upload 235 G of media to Filen. Derive the list from
      # the declared repos instead; adding a repo automatically enrolls it.
      declaredRepoPaths = map (repo: repo.path) (lib.attrValues config.services.borgbackup.repos);

      # The RNS bridge serves pricklepants' repo from woody's local disk
      # (/var/lib/borgbackup/pricklepants). Its ssh declaration points at the
      # same directory (rollback transport, ADR-0015), so the two transports
      # reference one repository; lib.unique keeps the walkers from visiting
      # it twice. On hosts that point repoPath at a parent tree, the
      # config-file check below skips the parent (not itself a repo).
      bridgeRepoPaths = lib.optional config.services.reticulum.rnshBorg.enable (
        toString config.services.reticulum.rnshBorg.repoPath
      );

      repoPaths = lib.unique (declaredRepoPaths ++ bridgeRepoPaths);

      # Generic per-host backup repos (modules/services/backup-client.nix).
      # Gated on the host's public key being present: a host without a
      # prepared borg keypair gets no repo entry yet (improvement session
      # 2026-11-12).
      backupHosts = [
        "lenny"
        "rex"
        "zurg"
        "slinky"
        "buzz"
      ];
      backupRepos = builtins.listToAttrs (
        map
          (host: {
            name = host;
            value = {
              path = "/mnt/nas/borgbackup/${host}";
              quota = "50G";
              authorizedKeysAppendOnly = [
                (builtins.readFile (../../secrets/common/ssh + "/${host}/borg:${host}.pub"))
              ];
            };
          })
          (
            builtins.filter (
              host: builtins.pathExists (../../secrets/common/ssh + "/${host}/borg:${host}.pub")
            ) backupHosts
          )
      );
    in
    {
      services.borgbackup.repos = {
        minetest = {
          path = "/mnt/nas/borgbackup/minetest";
          quota = "50G";
          authorizedKeysAppendOnly = [
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMHzhGXrb4GrFuRKi1bTdXcEz9J8vrGk/cn8KeDDlntI lnti"
          ];
        };
        minecraft-bedrock = {
          path = "/mnt/nas/borgbackup/minecraft-bedrock";
          quota = "50G";
          authorizedKeysAppendOnly = [
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIM5Y64l29rfKiDBGrLDllN6rRzoDeMiyLCaoPN8LYpAH jessie"
          ];
        };
        # One repo, two transports: the RNS bridge serves this directory and
        # this ssh entry is the ADR-0015 rollback path. It must stay in sync
        # with rnshBorg.repoPath (woody/configuration.nix). Previously this
        # pointed at /mnt/nas/borgbackup/pricklepants (the 2026-11-18 storage
        # move rewrote every repo path), but the bridge kept serving the
        # woody-local repo, leaving an empty duplicate on the NAS and a
        # Filen destination collision for the same basename.
        pricklepants = {
          path = "/var/lib/borgbackup/pricklepants";
          quota = "50G";
          authorizedKeysAppendOnly = [
            (builtins.readFile (../../secrets/common/ssh + "/pricklepants/borg:pricklepants.pub"))
          ];
        };
        # nextcloud = {
        #   path = "/var/lib/borgbackup/nextcloud";
        #   authorizedKeysAppendOnly = [];
        # };
        # vaultwarden = {
        #   path = "/var/lib/borgbackup/vaultwarden";
        #   authorizedKeysAppendOnly = [];
        # };
      }
      // backupRepos;

      # nixpkgs generates one bootstrap unit per repo that mkdirs the repo path
      # and then chowns it. On the NAS rclone mount uid/gid are fixed by the
      # mount options (borg:borg), so chown returns EPERM — and a permanently
      # failed unit is not cosmetic: upgrade-health counts any failed unit as a
      # broken generation and rolls back (modules/system/upgrade-health.nix).
      # mkdir stays best-effort (the repos already exist, and new repo dirs are
      # provisioned before their client is enrolled); the real failure signal is
      # a borg job's onFailure alert.
      systemd.services =
        lib.mapAttrs' (
          name: repo:
          lib.nameValuePair "borgbackup-repo-${name}" {
            script = lib.mkForce ''
              ${pkgs.coreutils}/bin/mkdir -p ${lib.escapeShellArg repo.path} 2>/dev/null || true
            '';
          }
        ) config.services.borgbackup.repos
        // {
          # Client keys are append-only (they can never delete), so retention
          # must run here as root. nixpkgs' borgbackup.jobs only prunes as part
          # of a backup (assertion requires paths/dumpCommand), which would
          # create junk archives just to satisfy its script — so this is a
          # direct service.
          #
          # No RequiresMountsFor on purpose: on the automounted NAS path a
          # failed mount would keep the unit from starting at all, so OnFailure
          # never fires. Accessing the path triggers the automount; a missing
          # repo path then fails loudly below.
          borg-prune = {
            description = "Prune + compact local borg repos (append-only clients cannot delete)";
            path = [ pkgs.borgbackup ];
            # Repos are owned by borg:borg; pruning/compacting as root leaves
            # root-owned index/segments behind, after which clients get EACCES.
            serviceConfig.User = "borg";
            serviceConfig.Group = "borg";
            script = ''
              set -euo pipefail
              repos=(
              ${lib.concatMapStringsSep "\n" (repo: "  ${lib.escapeShellArg repo}") repoPaths}
              )
              pruned=0
              for repo in "''${repos[@]}"; do
                if [ ! -d "$repo" ]; then
                  echo "ERROR: declared repo path is missing: $repo" >&2
                  exit 1
                fi
                if [ ! -f "$repo/config" ]; then
                  # A freshly declared repo is mkdir'd before the client's
                  # first push. It is not a borg repository yet; the client
                  # job owns the failure alert for that host.
                  echo "skip: not an initialized borg repo: $repo" >&2
                  continue
                fi
                borg prune --verbose "$repo" --keep-within 90d --keep-daily 7 --keep-weekly 4
                borg compact "$repo"
                pruned=$((pruned + 1))
              done
              if [ "$pruned" -eq 0 ]; then
                echo "ERROR: no initialized borg repos in the declared list" >&2
                exit 1
              fi
            '';
            # Prune failures used to be silent; page through the shared template.
            onFailure = lib.mkIf config.systemd.services."notify-telegram@".enable [
              "notify-telegram@%i.service"
            ];
          };

          # Cloud copy of the repos: the NAS/woody holds the local copy, Filen
          # the off-site one (decided 2026-11-12). rclone copy is incremental —
          # it skips unchanged segment files, so only new borg segments upload —
          # and deliberately never deletes: pruned segments stay in the cloud
          # copy, so a broken NAS/prune cannot propagate into the off-site
          # copy. Only declared repo paths are copied (including the rnsh
          # bridge's local pricklepants repo); the old service copied the whole
          # shared root, which meant 235 G of Immich media and failed after
          # ~16 h every day. Credentials: the filen service config already
          # deployed by the postgres-backup aspect (root reads the rendered
          # sops file). 05:30 leaves room after the weekly 03:30 prune/compact;
          # same no-RequiresMountsFor reasoning as borg-prune.
          nas-filen-copy = {
            description = "Mirror the declared borg repos to Filen";
            path = [ pkgs.rclone ];
            serviceConfig = {
              Type = "oneshot";
              # Bound the run: a stalled NAS or a slow uplink must not hold the
              # job (and the uplink) for days. The next daily run resumes
              # incrementally. RuntimeMaxSec is ignored for Type=oneshot; the
              # whole run is the "start" phase, so TimeoutStartSec bounds it.
              TimeoutStartSec = "4h";
            };
            script = ''
              set -euo pipefail
              repos=(
              ${lib.concatMapStringsSep "\n" (repo: "  ${lib.escapeShellArg repo}") repoPaths}
              )
              copied=0
              for repo in "''${repos[@]}"; do
                if [ ! -d "$repo" ]; then
                  echo "ERROR: declared repo path is missing: $repo" >&2
                  exit 1
                fi
                if [ ! -f "$repo/config" ]; then
                  echo "skip: not an initialized borg repo: $repo" >&2
                  continue
                fi
                name="''${repo##*/}"
                rclone copy "$repo" "filen:backup/nas-borgbackup/$name" \
                  --config ${config.sops.secrets."filen/postgres.conf".path} \
                  --exclude '*.partial' --bwlimit 4M \
                  --transfers 8 --stats-one-line --log-level INFO
                copied=$((copied + 1))
              done
              if [ "$copied" -eq 0 ]; then
                echo "ERROR: no initialized borg repos in the declared list" >&2
                exit 1
              fi
            '';
            onFailure = lib.mkIf config.systemd.services."notify-telegram@".enable [
              "notify-telegram@%i.service"
            ];
          };

          # Immich originals off-site. The share root also holds Immich media,
          # which the per-repo copy above deliberately skips: upload/ (images
          # uploaded through Immich) and library/ (external library imports)
          # are the only irreplaceable trees.
          # thumbs/, encoded-video/ and profile/ are regenerable derivations;
          # backups/ is the Immich database dump already pushed by
          # postgresqlBackup; myfolder/ and .Trash-1000 are not Immich data.
          # rclone copy never deletes, so the cloud copy is append-only: a bad
          # local delete cannot propagate. Separate timer and unit so a long
          # media copy cannot delay the repo mirror before the weekly prune
          # window.
          immich-filen-copy = {
            description = "Mirror Immich originals (upload, library) to Filen";
            path = [ pkgs.rclone ];
            serviceConfig = {
              Type = "oneshot";
              # See nas-filen-copy: oneshot ignores RuntimeMaxSec.
              TimeoutStartSec = "4h";
            };
            script = ''
              set -euo pipefail
              config=${config.sops.secrets."filen/postgres.conf".path}
              copied=0
              for sub in upload library; do
                src="/mnt/nas/borgbackup/$sub"
                if [ ! -d "$src" ]; then
                  echo "skip: no Immich $sub tree at $src" >&2
                  continue
                fi
                rclone copy "$src" "filen:backup/nas-borgbackup/$sub" \
                  --config "$config" \
                  --bwlimit 4M --transfers 8 --stats-one-line --log-level INFO
                copied=$((copied + 1))
              done
              if [ "$copied" -eq 0 ]; then
                echo "ERROR: neither Immich upload/ nor library/ exists on the NAS" >&2
                exit 1
              fi
            '';
            onFailure = lib.mkIf config.systemd.services."notify-telegram@".enable [
              "notify-telegram@%i.service"
            ];
          };
        };
      systemd.timers.borg-prune = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "Sun 03:30";
          Persistent = true;
        };
      };
      systemd.timers.nas-filen-copy = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "05:30";
          Persistent = true;
        };
      };
      systemd.timers.immich-filen-copy = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          # An hour after the repo mirror starts, so the two jobs do not share
          # the uplink at once.
          OnCalendar = "06:30";
          Persistent = true;
        };
      };
    };
}
