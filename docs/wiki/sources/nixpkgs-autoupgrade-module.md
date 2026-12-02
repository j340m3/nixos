# Source: system.autoUpgrade — module source + NixOS manual

`status: current (researched 2026-10-17)`

- Module source: `nixos/modules/tasks/auto-upgrade.nix`, nixpkgs master (fetched
  2026-10-17) — https://github.com/NixOS/nixpkgs/blob/master/nixos/modules/tasks/auto-upgrade.nix
- Manual: `nixos/doc/manual/installation/upgrading.chapter.md` (§Upgrading NixOS,
  §Automatic Upgrades) — https://raw.githubusercontent.com/NixOS/nixpkgs/master/nixos/doc/manual/installation/upgrading.chapter.md

## Options (current inventory, concrete names)

| Option | Default | Notes |
|---|---|---|
| `system.autoUpgrade.enable` | false | runs `nixos-upgrade.service` via systemd timer |
| `operation` | `"switch"` | enum `switch`/`boot`; which rebuild verb the upgrade runs |
| `flake` | null | flake URI; adds `--refresh --flake <uri>` to flags |
| `channel` | null | classic channels; mutually exclusive with `flake` |
| `upgrade` | true | adds `--upgrade` when channel is unset |
| `flags` | `[]` | extra nixos-rebuild args |
| `dates` | `"04:40"` | systemd.time(7) spec |
| `randomizedDelaySec` | `"0"` | + `fixedRandomDelay` (false) for consistent jitter |
| `persistent` | true | catch up on missed runs |
| `allowReboot` | false | reboot when built initrd/kernel/modules differ from booted |
| `rebootWindow` | null | `{lower,upper}` HH:MM window gating the reboot |
| `runGarbageCollection` | false | chain `nix-gc.service` on upgrade success |

## Service semantics (from the script)

- `nixos-upgrade` is a oneshot with `restartIfChanged=false` and
  `unitConfig.X-StopOnRemoval=false` (an hourly upgrade must not restart itself
  mid-switch).
- With `allowReboot`: it first runs `nixos-rebuild boot`, then compares
  `/run/booted-system/{initrd,kernel,kernel-modules}` with
  `/nix/var/nix/profiles/system/{...}`. Same → plain `nixos-rebuild switch` runs
  **regardless of the reboot window**. Different → `shutdown -r +1`, and if a
  `rebootWindow` is set and current time is outside it, prints *"Outside of
  configured reboot window, skipping."* — the switch is **not** performed either;
  the host retries after the next scheduled upgrade.
- The timer config sets `RandomizedDelaySec` / `FixedRandomDelay` /
  `Persistent`; service is bound to `network-online.target`.

Manual chapter (sec-upgrading-automatic) confirms: automatic upgrades create
`nixos-upgrade.service`; `allowReboot=true` reboots only if the new generation has a
different kernel/initrd/kernel-modules.

Consumer: `concepts/nixos-rollout-automation.md`.
