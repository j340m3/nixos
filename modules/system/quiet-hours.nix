# dendritic aspect (ADR 0014): quiet hours.
#
# The only noise source on woody is the EC-controlled fan. Its `hp` hwmon
# device exposes no fan/pwm control (pwm1_enable=2 only), so the fan curve
# cannot be driven from software. The levers that do exist are the package
# power limits (RAPL PL1/PL2), turbo, and the MSR temperature target.
#
# The operator used to apply `undervolt --temp 60` by hand at night. A watt
# cap is smoother: the temperature target throttles in bursts and makes the
# fan oscillate, while PL1/PL2 hold the package in a lower, steadier band.
# This aspect applies PL1/PL2 + no_turbo + a 75 C safety target either during
# a configured window (default 22:00–07:00) or around the clock (`always`),
# and restores the stock values at the end of a window. If the RAPL files
# are not writable (BIOS lock), it falls back to `--temp 60`, exactly like
# the manual habit.
#
# auto-cpufreq actively toggles no_turbo in its "auto" turbo mode, so the
# enter step stops it for the cap and leave starts it again. thermald is
# left alone (it is the safety daemon); the 15-minute ensure run re-applies
# the cap if thermald or anything else moved the limits. Outside the window
# the ensure step does nothing, so a manual `systemctl start
# quiet-hours-enter` is not undone by the scheduler; with `always` it never
# no-ops and the window timers are not installed.
_: {
  flake.modules.nixos.quiet-hours =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.quietHours;
      microwatts = watts: toString (watts * 1000000);
      systemctl = "${pkgs.systemd}/bin/systemctl";
      undervolt = "${pkgs.undervolt}/bin/undervolt";

      turboBlock = lib.optionalString cfg.disableTurbo ''
        if [ -w /sys/devices/system/cpu/intel_pstate/no_turbo ]; then
          if ! printf '1\n' > /sys/devices/system/cpu/intel_pstate/no_turbo 2>/dev/null; then
            echo "quiet-hours: warning: could not disable turbo"
          fi
        else
          echo "quiet-hours: warning: no_turbo is not writable"
        fi
      '';

      # Applied by the 22:00 timer, the boot check, and manual starts.
      applyScript = pkgs.writeShellScript "quiet-hours-apply" ''
        set -euo pipefail
        export LC_ALL=C

        # auto-cpufreq's "auto" turbo mode rewrites no_turbo on its own; stop
        # it before touching the MSR, otherwise the write is undone within
        # seconds. It is started again by quiet-hours-leave.
        if ${systemctl} is-active --quiet auto-cpufreq.service; then
          echo "quiet-hours: stopping auto-cpufreq for the quiet window"
          ${systemctl} stop auto-cpufreq.service
        fi

        rapl=/sys/class/powercap/intel-rapl:0
        pl1=${microwatts cfg.longPowerLimitW}
        pl2=${microwatts cfg.shortPowerLimitW}
        stock1=${microwatts cfg.stockLongPowerLimitW}

        mode=rapl
        if [ -w "$rapl/constraint_0_power_limit_uw" ] && [ -w "$rapl/constraint_1_power_limit_uw" ]; then
          if ! printf '%s\n' "$pl1" > "$rapl/constraint_0_power_limit_uw" 2>/dev/null; then
            mode=temp
          elif ! printf '%s\n' "$pl2" > "$rapl/constraint_1_power_limit_uw" 2>/dev/null; then
            mode=temp
          else
            got1=$(cat "$rapl/constraint_0_power_limit_uw" 2>/dev/null || true)
            got2=$(cat "$rapl/constraint_1_power_limit_uw" 2>/dev/null || true)
            echo "quiet-hours: RAPL read-back PL1=''${got1:-?}uW PL2=''${got2:-?}uW"
            # A BIOS that ignores the write leaves the stock value; that is
            # not a cap, so fall back to the temperature target instead.
            if [ -z "$got1" ] || [ "$got1" -ge "$stock1" ]; then
              echo "quiet-hours: RAPL PL1 write did not stick (BIOS/EC), falling back"
              mode=temp
            fi
          fi
        else
          echo "quiet-hours: RAPL powercap is not writable, falling back"
          mode=temp
        fi

        if [ "$mode" = rapl ]; then
          temp=${toString cfg.safetyTempC}
        else
          temp=${toString cfg.fallbackTempC}
        fi

        ${turboBlock}

        if ! ${undervolt} --temp "$temp"; then
          echo "quiet-hours: warning: undervolt --temp $temp failed (MSR locked?)"
        fi
        echo "quiet-hours: active (mode $mode, temperature target $temp C)"
      '';

      # Unconditional: the 07:00 timer and manual starts both use it.
      restoreScript = pkgs.writeShellScript "quiet-hours-restore" ''
        set -euo pipefail
        export LC_ALL=C

        rapl=/sys/class/powercap/intel-rapl:0
        pl1=${microwatts cfg.stockLongPowerLimitW}
        pl2=${microwatts cfg.stockShortPowerLimitW}

        if [ -w "$rapl/constraint_0_power_limit_uw" ]; then
          printf '%s\n' "$pl1" > "$rapl/constraint_0_power_limit_uw" 2>/dev/null \
            || echo "quiet-hours: warning: could not restore PL1"
        fi
        if [ -w "$rapl/constraint_1_power_limit_uw" ]; then
          printf '%s\n' "$pl2" > "$rapl/constraint_1_power_limit_uw" 2>/dev/null \
            || echo "quiet-hours: warning: could not restore PL2"
        fi

        if [ -w /sys/devices/system/cpu/intel_pstate/no_turbo ]; then
          printf '0\n' > /sys/devices/system/cpu/intel_pstate/no_turbo 2>/dev/null \
            || echo "quiet-hours: warning: could not re-enable turbo"
        fi

        if ! ${undervolt} --temp ${toString cfg.stockTempC}; then
          echo "quiet-hours: warning: could not restore the temperature target"
        fi

        if ${systemctl} is-enabled --quiet auto-cpufreq.service; then
          ${systemctl} start auto-cpufreq.service
        fi

        echo "quiet-hours: stock power limits restored"
      '';

      # Re-applies after thermald (or another actor) moves the limits, and
      # catches a boot. In window mode it runs inside the window only: outside
      # the window it does nothing on purpose so a manual enter/leave pair is
      # not overridden by the scheduler. In always mode it always checks.
      ensureScript = pkgs.writeShellScript "quiet-hours-ensure" ''
        set -euo pipefail
        export LC_ALL=C

        ${lib.optionalString (!cfg.always) ''
          now=$(${pkgs.coreutils}/bin/date +%H:%M)
          start=${lib.escapeShellArg cfg.start}
          end=${lib.escapeShellArg cfg.end}

          in_window=0
          if [[ "$start" < "$end" ]]; then
            if [[ ! "$now" < "$start" && "$now" < "$end" ]]; then in_window=1; fi
          else
            if [[ ! "$now" < "$start" || "$now" < "$end" ]]; then in_window=1; fi
          fi
          if [ "$in_window" -ne 1 ]; then
            exit 0
          fi
        ''}
        if ${systemctl} is-active --quiet auto-cpufreq.service; then
          exec ${applyScript}
        fi

        rapl=/sys/class/powercap/intel-rapl:0
        pl1=${microwatts cfg.longPowerLimitW}
        pl2=${microwatts cfg.shortPowerLimitW}
        if [ -r "$rapl/constraint_0_power_limit_uw" ] && [ -r "$rapl/constraint_1_power_limit_uw" ]; then
          cur1=$(cat "$rapl/constraint_0_power_limit_uw" 2>/dev/null || true)
          cur2=$(cat "$rapl/constraint_1_power_limit_uw" 2>/dev/null || true)
          turbo=$(cat /sys/devices/system/cpu/intel_pstate/no_turbo 2>/dev/null || true)
          if [ -z "$cur1" ] || [ -z "$cur2" ]; then
            exec ${applyScript}
          fi
          turbo_ok=1
          ${lib.optionalString cfg.disableTurbo ''if [ "$turbo" != 1 ]; then turbo_ok=0; fi''}
          if [ "$cur1" -le "$pl1" ] && [ "$cur2" -le "$pl2" ] && [ "$turbo_ok" = 1 ]; then
            exit 0
          fi
        fi

        exec ${applyScript}
      '';
    in
    {
      options.quietHours = {
        enable = lib.mkEnableOption "quiet hours: cap package power and disable turbo";

        always = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Apply the cap around the clock instead of only during the
            `start`–`end` window. When true, the enter/leave timers are not
            installed and the ensure timer re-applies the cap continuously.
          '';
        };

        start = lib.mkOption {
          type = lib.types.str;
          default = "22:00";
          example = "23:00";
          description = "Local time (HH:MM) at which the night cap is applied; ignored when always is true.";
        };

        end = lib.mkOption {
          type = lib.types.str;
          default = "07:00";
          example = "06:30";
          description = "Local time (HH:MM) at which the stock limits are restored; ignored when always is true.";
        };

        longPowerLimitW = lib.mkOption {
          type = lib.types.int;
          default = 18;
          description = "RAPL PL1 (sustained package power limit) in watts for the quiet window.";
        };

        shortPowerLimitW = lib.mkOption {
          type = lib.types.int;
          default = 28;
          description = "RAPL PL2 (burst package power limit) in watts for the quiet window.";
        };

        disableTurbo = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Disable Intel turbo boost during the quiet window (caps at the non-turbo frequency).";
        };

        safetyTempC = lib.mkOption {
          type = lib.types.int;
          default = 75;
          description = ''
            MSR temperature target used as a safety net when the RAPL power
            cap is applied. It is not the primary lever: the watt cap keeps
            the package below it, and it only catches a fan failure.
          '';
        };

        fallbackTempC = lib.mkOption {
          type = lib.types.int;
          default = 60;
          description = ''
            Temperature target used when the RAPL powercap files are not
            writable (BIOS/EC lock). This is the manual `undervolt --temp 60`
            behaviour, kept as a fallback rather than the default.
          '';
        };

        stockLongPowerLimitW = lib.mkOption {
          type = lib.types.int;
          default = 35;
          description = "PL1 restored at the end of the window.";
        };

        stockShortPowerLimitW = lib.mkOption {
          type = lib.types.int;
          default = 60;
          description = "PL2 restored at the end of the window.";
        };

        stockTempC = lib.mkOption {
          type = lib.types.int;
          default = 100;
          description = "Temperature target restored at the end of the window.";
        };
      };

      config = lib.mkIf cfg.enable {
        assertions = lib.optionals (!cfg.always) [
          {
            assertion = builtins.match "[0-2][0-9]:[0-5][0-9]" cfg.start != null;
            message = "quietHours.start must be HH:MM";
          }
          {
            assertion = builtins.match "[0-2][0-9]:[0-5][0-9]" cfg.end != null;
            message = "quietHours.end must be HH:MM";
          }
          {
            assertion = cfg.start != cfg.end;
            message = "quietHours.start and quietHours.end must differ";
          }
        ];

        # `undervolt` opens /dev/cpu/*/msr; make sure the module is there even
        # on a host where nothing else has loaded it yet.
        boot.kernelModules = [ "msr" ];

        systemd.services.quiet-hours-enter = {
          description = "Quiet hours: cap package power and disable turbo";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = applyScript;
            ProtectSystem = "full";
            ProtectHome = true;
            PrivateTmp = true;
            NoNewPrivileges = true;
          };
        };

        systemd.services.quiet-hours-leave = lib.mkIf (!cfg.always) {
          description = "Quiet hours: restore the stock power limits";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = restoreScript;
            ProtectSystem = "full";
            ProtectHome = true;
            PrivateTmp = true;
            NoNewPrivileges = true;
          };
        };

        systemd.services.quiet-hours-ensure = {
          description = "Quiet hours: re-apply the night cap if it drifted";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = ensureScript;
            ProtectSystem = "full";
            ProtectHome = true;
            PrivateTmp = true;
            NoNewPrivileges = true;
          };
        };

        systemd.timers.quiet-hours-enter = lib.mkIf (!cfg.always) {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "*-*-* ${cfg.start}:00";
            Persistent = false;
          };
        };

        systemd.timers.quiet-hours-leave = lib.mkIf (!cfg.always) {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "*-*-* ${cfg.end}:00";
            Persistent = false;
          };
        };

        systemd.timers.quiet-hours-ensure = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "*:0/15";
            # A boot must not wait for the next quarter hour to get the cap;
            # in window mode the script no-ops outside the window.
            OnBootSec = "3min";
            Persistent = false;
          };
        };
      };
    };
}
