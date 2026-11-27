# ADR-0022: Quiet hours for woody

**Date**: 2026-11-27
**Status**: accepted
**Deciders**: jeromeb

## Context

woody (HP ProDesk 600 G4 DM, i5-8500T) is the fleet's loghost, borg server,
harmonia cache, artifact publisher, and an RDP desktop, and it stands in the
living room. Its only noise source is the EC-controlled fan: the `hp` hwmon
device exposes no fan/pwm control (`pwm1_enable=2` only), so software cannot
set a fan curve. The operator used to run `sudo undervolt --temp 60` by hand
at night — an MSR temperature target that throttles in bursts — and restore
`--temp 100` in the morning.

Night load is real: the hourly `nixos-upgrade` build, the hourly
artifact-publisher binfmt builds (slinky's aarch64 kernel can take hours),
immich ML, and borg clients. The box was at 70–76 °C and load ~14 at 18:31.
A 2018 ProDesk with a 35 W PL1 is warm under that load; the fan follows the
package temperature.

The existing reboot window (22:00–08:00) put a POST fan burst inside the
quiet window. The box is inaudible at idle, so relocation or cleaning is not
required; the problem is sustained load.

## Decision

Add a reusable `quiet-hours` aspect (`modules/system/quiet-hours.nix`) and
enable it on woody from 22:00 to 07:00 local time:

- RAPL PL1 = 18 W and PL2 = 28 W (stock 35/60 W), written to
  `/sys/class/powercap/intel-rapl:0/constraint_{0,1}_power_limit_uw`;
- turbo disabled (`intel_pstate/no_turbo=1`);
- `undervolt --temp 75` as a safety net, not the primary lever;
- if the RAPL write does not stick (BIOS/EC lock), fall back to
  `undervolt --temp 60`, the manual behaviour;
- stop `auto-cpufreq` for the window (its `turbo=auto` mode rewrites
  `no_turbo`) and start it again at 07:00;
- leave `thermald` running; a 15-minute `ensure` unit re-applies the cap
  inside the window if thermald or anything else moves the limits;
- boot check at +3 min so a boot inside the window is capped;
- manual `systemctl start quiet-hours-enter` / `quiet-hours-leave` for
  daytime use; the ensure unit does nothing outside the window, so manual
  overrides are not undone.

The heavy night jobs keep their schedules; the watt cap slows them instead
of deferring them, so fleet updates and backups are not stalled.

woody's own `system.autoUpgrade.rebootWindow` moves to 20:00–22:00 (the fleet
default stays 22:00–08:00) so the POST fan burst happens before the quiet
window. `update.nix`'s `upper` becomes `lib.mkDefault` so a host can override
it.

## Alternatives Considered

### Temperature target only (the manual habit, scheduled)

- **Pros**: exactly what the operator already trusts; one MSR write.
- **Cons**: throttles in bursts, the fan oscillates, and there is no control
  over the sustained watt band; a 60 °C target trades a lot of performance
  for the last few dB.
- **Why not**: a watt cap is smoother; the temperature target becomes a
  safety net instead of the primary lever.

### Move the box out of the living room / clean the fan

- **Pros**: removes the problem entirely; idle is already inaudible.
- **Cons**: needs a new location with Ethernet and power; the box is also an
  RDP desktop.
- **Why not**: not needed while the noise is load-driven; keep it as the
  fallback if the cap is not enough.

### Defer or stop the heavy night jobs

- **Pros**: quieter still.
- **Cons**: stalls the artifact publisher and fleet updates and complicates
  the schedules; the cap already makes the jobs quiet.
- **Why not**: the cap is sufficient and keeps the fleet update path intact.

### Software fan control

- **Pros**: direct.
- **Cons**: the `hp` hwmon device has no `pwm1` or `fan1_input`; the EC owns
  the curve.
- **Why not**: impossible on this hardware.

## Consequences

### Positive

- The fan stays in a low band under the night load; the manual `undervolt`
  habit is no longer needed.
- The cap is declarative, survives reboots via the boot ensure, and can be
  applied or restored manually.
- The fleet update path and borg schedule are unchanged.

### Negative

- Night builds (including the artifact publisher) run slower; a long aarch64
  kernel build can stretch past the window and be capped until 07:00.
- If the RAPL write is BIOS-locked, the fallback is the blunt 60 °C target.
- `auto-cpufreq` is stopped for the window, so its turbo/EPP management is
  absent until 07:00 (the governor and EPP stay at their last values).

### Risks

- `thermald --adaptive` may move the limits; the 15-minute ensure catches it.
- A missed 07:00 leave (suspend) can leave the cap on into the day; the
  desktop does not suspend, and `systemctl start quiet-hours-leave` is the
  manual fix.
- PL2's read-only max is reported as 0 on this BIOS; the restore uses the
  observed stock 60 W.

## References

- `modules/system/quiet-hours.nix`
- `modules/hosts/woody/configuration.nix`
- `modules/system/update.nix` (rebootWindow upper is now `mkDefault`)
- Wiki: [Woody quiet hours](../wiki/syntheses/woody-quiet-hours.md)
