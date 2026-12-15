# ADR-0023: Always-on power cap for woody

**Date**: 2026-12-15
**Status**: accepted
**Deciders**: jeromeb

## Context

[ADR-0022](0022-woody-quiet-hours.md) introduced the `quiet-hours` aspect and
enabled it on woody only from 22:00 to 07:00. The operator wants the package
power cap to apply all the time, not just overnight, so the living-room fan
stays quiet under daytime load as well.

The underlying firmware/thermal constraints are unchanged: the EC owns the fan
curve, RAPL PL1/PL2 and `no_turbo` are the usable levers, and `thermald` stays
enabled as the safety daemon.

## Decision

Add `quietHours.always` to the aspect and set it on woody. With `always = true`:

- RAPL PL1 = 18 W, PL2 = 28 W, turbo disabled, and the 75 °C safety target
  (or the 60 °C fallback) apply around the clock;
- `auto-cpufreq` stays stopped so it cannot rewrite `no_turbo`;
- the 22:00/07:00 enter/leave timers and the restore service are not installed;
- the ensure timer still runs every 15 minutes and at boot +3 minutes, now
  re-applying the cap without a time-window check.

The cap values, fallback behaviour, reboot window (20:00–22:00 on woody), and
heavy-job schedules are unchanged.

## Alternatives Considered

### Keep the overnight window and add a daytime window

- **Pros**: no module change beyond options.
- **Cons**: still leaves uncapped periods unless the windows cover the whole
  day, and start/end cannot express a 24-hour window.
- **Why not**: the operator explicitly wants the cap at all times.

### Change the host defaults instead of adding an option

- **Pros**: smaller module.
- **Cons**: removes the reusable window behaviour and makes reverting to
  overnight-only a code change.
- **Why not**: `always` keeps the existing mode available.

## Consequences

### Positive

- The fan stays in the capped band under daytime as well as overnight load.
- The configuration is declarative and survives reboots via the ensure timer.

### Negative

- Builds, including the artifact publisher and hourly `nixos-upgrade`, run
  slower during the day.
- `auto-cpufreq` is permanently stopped on woody while the cap is active.
- There is no scheduled restore to stock limits; the ensure timer overrides a
  manual restore within 15 minutes.

### Risks

- `thermald --adaptive` may move the limits; the 15-minute ensure catches it.
- If the RAPL write is BIOS-locked, the blunt 60 °C fallback applies all day.

## References

- Supersedes: [ADR-0022](0022-woody-quiet-hours.md)
- `modules/system/quiet-hours.nix`
- `modules/hosts/woody/configuration.nix`
- Wiki: [Woody quiet hours](../wiki/syntheses/woody-quiet-hours.md)
