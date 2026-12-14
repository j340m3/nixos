# dendritic aspect (ADR 0014): upgrade-health absorbed from _common/upgradeHealth.nix.
_: {
  flake.modules.nixos.upgrade-health =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      options.upgradeHealth = {
        enable = lib.mkEnableOption "roll back the host when systemd reports failed units";

        rollback = {
          enable = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Roll back to the previous generation and reboot when a failed unit is detected. When false, only notify.";
          };
        };

        settleDelay = lib.mkOption {
          type = lib.types.str;
          default = "5m";
          description = ''
            How long to wait after the check is triggered before judging the host.
            The trigger is either boot or a successful `nixos-upgrade.service`, so
            this is the only settle delay there is. Raise it on a host whose
            activation is slower than the default.
          '';
        };
      };

      # every host imports this module, so nothing at all is defined unless a host
      # opts in
      config = lib.mkIf config.upgradeHealth.enable {
        systemd.services.nixos-upgrade-health = {
          serviceConfig.Type = "oneshot";
          description = "Rolls the host back to the previous generation and reboots when systemd reports a failed unit. The guard file holds the failed-unit list of the last rollback, so one broken unit causes one rollback rather than one per hour.";
          # no preStart sleep here, deliberately: this unit used to carry the settle
          # delay and hang off multi-user.target, so every interactive rebuild
          # blocked for the whole delay. switch-to-configuration starts
          # multi-user.target, a oneshot with a blocking preStart must finish before
          # its target is reached, and --wait waits for that. observed on
          # pricklepants as a five minute rebuild "stuck" after "restarting
          # sysinit-reactivation.target". the delay belongs to the scheduler below,
          # which returns immediately.
          script = ''
            guard=/var/lib/nixos-upgrade-health
            ${pkgs.coreutils}/bin/install -d -m 0755 "$guard"
            # One check at a time. The boot trigger and the post-upgrade
            # trigger can land together, and two runs racing on the guard file
            # would each decide the set was new and page twice.
            exec 9>"$guard/lock"
            if ! ${pkgs.util-linux}/bin/flock -n 9; then
              echo "upgrade-health: another check holds the lock, skipping"
              exit 0
            fi
            failed=$(${pkgs.systemd}/bin/systemctl --failed --plain --no-legend)
            # never act on our own past failure. a failed unit survives a
            # nixos-rebuild switch, so on a later good generation this service would
            # find itself listed and roll back a perfectly healthy host. the notify
            # units go too: a host without its telegram secrets fails them
            # permanently, and that alone is not a reason to roll back.
            # nixos-upgrade.service and nixos-rebuild-switch-to-configuration.service
            # go for the opposite reason: they fail when an upgrade did not apply,
            # which means the host is still running its previous, working
            # generation. rolling back there moves it one generation further back
            # and fixes nothing. only units that say the running system is broken
            # are worth undoing a generation over.
            # errors from this script stay in its own journal.
            # grep reads the whole list, so nothing here closes the pipe early, and
            # the `|| true` covers only grep exiting 1 with an empty result: a
            # failing systemctl above is still fatal under set -e.
            # `grep` is not part of coreutils: it is its own package, so coreutils'
            # bin/grep names a store path that resolves but holds no such file. The
            # `|| true` below then swallows that failure, $failed comes out empty and
            # this script reports a healthy host no matter what is broken. gnugrep is
            # the package that actually has bin/grep.
            failed=$(printf '%s\n' "$failed" | ${pkgs.gnugrep}/bin/grep -E -v '^(nixos-upgrade-health\.service|notify-telegram@[^ ]+|nixos-upgrade\.service|nixos-rebuild-switch-to-configuration\.service) ' || true)
            if [ -z "$failed" ]; then
              # healthy: clear the guard, so a later unrelated failure can roll back
              # again instead of being mistaken for the one already handled
              ${pkgs.coreutils}/bin/rm -f "$guard/rolled-back-from"
              echo "upgrade-health: no failed units, nothing to do"
              exit 0
            fi
            # Reduce the list to bare unit names, sorted, so the guard key is
            # stable when systemd reorders its output and does not include the
            # free-text description (which would make the "same set" test miss
            # whenever a unit description changed).
            failed_units=$(printf '%s\n' "$failed" | ${pkgs.gawk}/bin/awk 'NF { print $1 }' | LC_ALL=C ${pkgs.coreutils}/bin/sort -u)
            if [ -z "$failed_units" ]; then
              # healthy: clear the guard, so a later unrelated failure can alert
              # again instead of being mistaken for the one already handled
              ${pkgs.coreutils}/bin/rm -f "$guard/rolled-back-from"
              echo "upgrade-health: no failed units, nothing to do"
              exit 0
            fi
            # one alert per distinct failed set on this host. this check is
            # re-armed after every successful hourly nixos-upgrade even when
            # nothing changed, so notifying before this guard meant a single
            # permanently failed unit produced an alert every hour (woody's
            # NetworkManager-ensure-profiles on 2026-11-23). record the set
            # first; a healthy run clears it, so a relapse alerts again.
            # keying on host + sorted units also makes the guard independent of
            # a generation: an hourly autoUpgrade mints a new profile link every
            # time even when the store path is unchanged, so a generation key
            # would never match and the host would alert or roll back forever.
            key="${config.networking.hostName}:$failed_units"
            if [ "$(${pkgs.coreutils}/bin/cat "$guard/rolled-back-from" 2>/dev/null || true)" = "$key" ]; then
              echo "upgrade-health: same failed set as last time, already reported, staying quiet"
              exit 0
            fi
            # record the failed units first, so a rollback or notification that
            # itself fails is not retried on every trigger
            printf '%s\n' "$key" > "$guard/rolled-back-from"
            # Only units without an onFailure of their own are collected here.
            # borg-prune, artifact-publisher and nixos-upgrade each page through
            # their own notify-telegram dependency; repeating them from this
            # unit is exactly what produced the duplicate alerts on 2026-12-14.
            # Everything else goes into one aggregate message.
            notify_units=()
            for unit in $failed_units; do
              if [ -z "$(${pkgs.systemd}/bin/systemctl show -p OnFailure --value "$unit")" ]; then
                notify_units+=("$unit")
              fi
            done
            # notify before deciding about the rollback. this waits for the
            # notification rather than queueing it: a rollback reboots
            # immediately, and systemd stops starting queued jobs during
            # shutdown, so a queued alert is the one alert most likely to be
            # lost. a failing notification is tolerated by the ||, and a hanging
            # one is bounded by its own timeout, so it cannot hold up the
            # rollback indefinitely.
            if [ "''${#notify_units[@]}" -gt 0 ]; then
              echo "upgrade-health: notifying for ''${notify_units[*]}"
              ${config.notifyTelegramFailedUnits} "''${notify_units[@]}" ||
                echo "upgrade-health: aggregate notification failed, continuing"
            else
              echo "upgrade-health: every failed unit owns its own alert, staying quiet"
            fi
            # opt-in gate: when rollback is disabled, notify once and stay put.
            if [ "${if config.upgradeHealth.rollback.enable then "1" else "0"}" != "1" ]; then
              echo "upgrade-health: rollback disabled, not rolling back"
              exit 0
            fi
            # --no-reexec: the re-exec path builds from /etc/nixos, which is stale
            # here; a rollback only needs nix-env on the system profile.
            ${pkgs.nixos-rebuild}/bin/nixos-rebuild --no-reexec --rollback switch
            echo "upgrade-health: rolled back, rebooting"
            ${pkgs.systemd}/bin/systemctl reboot
          '';
        };

        # the settle delay, and both windows. this unit does nothing but arm a
        # transient timer, so it returns immediately and nothing downstream waits on
        # the delay: multi-user.target is released as soon as systemd-run returns,
        # and onSuccess is off the rebuild's critical path. both windows use it, so
        # one delay still covers both.
        #
        # a transient timer rather than a static systemd.timers entry, because the
        # two windows have to re-arm: a static timer with OnBootSec fires once per
        # boot and an upgrade inside that window would be missed. no --unit is given
        # to systemd-run so it generates a fresh name per trigger, otherwise the
        # second trigger in a boot fails on the name already existing.
        # AccuracySec is 1s because the default is 1min, which would let a 5m delay
        # land up to a minute late on every host.
        systemd.services.nixos-upgrade-health-schedule = {
          wantedBy = [ "multi-user.target" ];
          serviceConfig.Type = "oneshot";
          description = "Arms the upgrade health check to run once after the settle delay.";
          script = ''
            ${pkgs.systemd}/bin/systemd-run \
              --on-active=${config.upgradeHealth.settleDelay} \
              --timer-property=AccuracySec=1s \
              ${pkgs.systemd}/bin/systemctl start nixos-upgrade-health.service
          '';
        };

        # upgrade window. onSuccess is the native way to be activated when
        # nixos-upgrade.service succeeds, which covers `nixos-rebuild switch` and
        # the reboot it may schedule. running the check twice in one boot is
        # harmless: it is idempotent.
        systemd.services.nixos-upgrade.onSuccess = lib.mkIf config.system.autoUpgrade.enable [
          "nixos-upgrade-health-schedule.service"
        ];
      };
    };
}
