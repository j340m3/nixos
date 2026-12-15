# Woody quiet hours

Compiled 2026-11-27 while automating overnight silence for the living-room
host. Decision in [ADR-0022](../../adr/0022-woody-quiet-hours.md); the module
is `modules/system/quiet-hours.nix`.

## Why the fan is the only problem

woody is an HP ProDesk 600 G4 DM with a single NVMe and no spinning disk, so
the EC-controlled blower is the only noise source. `hwmon2` (`hp`, HP WMI)
exposes only `name` and `pwm1_enable=2`:

```
/sys/class/hwmon/hwmon2/name         -> hp
/sys/class/hwmon/hwmon2/pwm1_enable   -> 2   # EC automatic
# no fan1_input, no pwm1, no pwm1_min/max, no temp1_*
```

There is no software fan curve on this machine. The BIOS/EC owns it, and
`/sys/devices/platform/hp-wmi/` has no fan node.

## The levers that do exist

- **RAPL package power**: `intel-rapl:0` PL1 (`constraint_0`) is 35 W and
  writable; PL2 (`constraint_1`) is 60 W. `constraint_0_max_power_uw` is
  35 W, so PL1 can only be lowered. PL2's `max` reads 0 (unknown), but the
  limit itself is writable.
- **Turbo**: `/sys/devices/system/cpu/intel_pstate/no_turbo` (0/1).
- **MSR temperature target**: what `undervolt --temp N` writes — the
  operator's old habit (`--temp 60` at night, `--temp 100` in the morning).
- **Frequency**: `intel_pstate=passive` with `intel_cpufreq`/`schedutil`,
  EPP `balance_power`, scaling max 3.5 GHz.

A watt cap is smoother than a temperature target: the target throttles in
bursts and makes the fan oscillate, while PL1 holds the package in a lower,
steadier band. The target remains useful as a 75 °C safety net (fan failure)
and as the fallback if the BIOS ignores RAPL writes.

## Actors that fight the levers

- `auto-cpufreq` 3.1.0 runs with charger `turbo=auto`, which rewrites
  `no_turbo` based on load. A one-shot `no_turbo=1` does not stick while it
  runs.
- `thermald --adaptive` may adjust power limits. It is a safety daemon, so
  the module leaves it running and re-applies the cap on a 15-minute timer.

The module therefore stops `auto-cpufreq` while the cap is active and starts it
again at the end of a window; `thermald` stays up.

## The window

Originally 22:00–07:00 local time. [ADR-0023](../../adr/0023-woody-always-capped.md)
changed woody to `quietHours.always = true` (2026-12-15), so the cap now runs
around the clock: PL1 18 W, PL2 28 W, turbo disabled, and the safety target
75 °C (or the 60 °C fallback).

In always mode the enter/leave timers and the restore unit are not installed.
The ensure unit runs every 15 minutes and at boot +3 minutes and re-applies the
cap if it drifted.

In the original window mode (still available when `always = false`):

| Unit | Trigger | Action |
|---|---|---|
| `quiet-hours-enter.timer` | 22:00 | unconditional enter |
| `quiet-hours-leave.timer` | 07:00 | unconditional leave |
| `quiet-hours-ensure.timer` | every 15 min + boot +3 min | enter only if inside the window and values drifted |

The ensure unit is intentionally inert outside the window in that mode, so
`systemctl start quiet-hours-enter` (daytime silencing) is not undone by the
scheduler; `systemctl start quiet-hours-leave` restores.

## Reboots

A reboot is a loud HP POST burst, and woody's old window (22:00–08:00) put it
inside the quiet hours. woody now reboots 20:00–22:00, before the window; the
fleet default is unchanged. `modules/system/update.nix` had `upper` as a
plain definition, which blocked the override; it is now `lib.mkDefault`.

## Current baseline (2026-11-27, before activation)

- Load average 14.3–15.2 on 6 threads at 18:31, package 70–76 °C.
- Top consumers: immich ML ~75 %, woody's hourly `nixos-upgrade` build ~44 %,
  Xorg/RDP ~33 %, artifact-publisher metadata, rnsh, rclone.
- Fan inaudible at idle (operator), so no cleaning/relocation is needed yet.
- RAPL writes have not been tested as root from this session; the module
  detects a non-sticking write and falls back to `--temp 60`.

## Open items

- Confirm after activation that `constraint_0_power_limit_uw` really reads
  18 W and the fan drops; otherwise the fallback is the 60 °C target.
- If 18 W is still audible, lower PL1 to 12–15 W. If it is too slow, set
  `quietHours.always = false` to restore the 22:00–07:00 window.
- `swww`/`awww` and other slinky follow-ups are unrelated.
