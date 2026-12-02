# Concept: NixOS generations, activation and nixos-rebuild

`status: current (researched 2026-10-17)`

Sources: `sources/nixpkgs-system-switch.md`, `sources/nixos-rebuild-ng.md`,
repo files (`Justfile`, `modules/common/upgradeHealth.nix`).

## The three links

- `/nix/var/nix/profiles/system` — the system profile: an indirect GC root holding
  `system-<N>-link` generation links; also the boot-default selector.
- `/run/current-system` — symlink to the *activated* toplevel
  (`system-<N>-link` dereferenced to its store path).
- `/nix/var/nix/profiles/system-<N>-link` — one GC root per generation; the boot
  loader menu points at these. Generation links, not the store paths, keep closures
  alive for GC.

## What each nixos-rebuild verb does

| Verb | build | set system profile | activate now | boot default |
|---|---|---|---|---|
| `switch` | yes | yes | yes | yes |
| `boot` | yes | yes | no | yes |
| `test` | yes | **no** | yes | no |
| `build` | yes | no | no | no |

`test`'s key property: a reboot (or crash) returns you to the last `switch`/`boot`
generation — the "safe experiment" lever the fleet leans on
(`Justfile` test recipe comment "reverts on reboot").
Verified semantics for `switch`/`boot` = `set_profile` then
`switch-to-configuration`; `test` = activation only (ng `services.py`, see
`sources/nixos-rebuild-ng.md`). Since 25.11 `nixos-rebuild` *is*
`nixos-rebuild-ng` (Python rewrite, default since 25.11, bash implementation
removed; `pkgs.nixos-rebuild` aliases to ng since 2025-12-02).

## What happens during a switch (activated units get restarted)

`switch-to-configuration` compares unit files of the running system vs the new
toplevel and, in fixed order (stop → `$out/activate` → reset-failed →
daemon-reload → sysinit-reactivation → reload → restart → start), applies diffs
(`sources/nixpkgs-system-switch.md`). Any changed unit file restarts that service
unless it opts out (`restartIfChanged=false`, `reloadIfChanged=true`,
`X-StopOnRemoval=false` — the knobs `nixos-upgrade` itself uses,
`sources/nixpkgs-autoupgrade-module.md`). This is why a plain
`just rebuild <host>` can bounce daemons it did not explicitly touch — see the
traps in `concepts/nixos-rollout-automation.md`. Activation is wrapped in
`systemd-run` (survives SSH disconnects).

Note: a **failed unit survives a** `switch` — systemd keeps showing it failed
across generations, which is why the fleet's health check filters its own past
failures out before judging (`modules/common/upgradeHealth.nix:42-62`).

## Remote flags (`Justfile` recipes)

- `--use-remote-sudo` — ng: deprecated alias of `--elevate=sudo`; prefixes remote
  (`--target-host`/`--build-host`) commands with sudo (`sources/nixos-rebuild-ng.md`).
  On purely local runs (no `--target-host`) it is inert, so `Justfile`
  can pass it unconditionally.
- `--target-host <h>` — build locally, copy closure, activate remotely;
  `--build-host <h>` — build remotely, copy back (or straight to a simultaneously
  set target). Closures are shipped via `nix copy-closure`, honoring
  `--use-substitutes`.
- Closures lack a signature by a trusted key → the requester needs
  `nix.settings.trusted-users` on the target machine (`sources/nix-manual-distributed-builds.md`).

## Rollback paths

1. **Boot menu** — previous generation stays bootable while
   `boot.loader.grub.configurationLimit >= 2` (ADR-0007 prerequisite).
2. **`nixos-rebuild --rollback switch|boot`** — runs `nix-env --rollback -p
   /nix/var/nix/profiles/system`, then activates that generation (ng nix.py). The
   form `nixos-rebuild rollback` (positional) is **not** valid ng syntax — see
   contradiction below.
3. **`nixos-rebuild --rollback test`** — activates the previous generation via a
   temporary profile without touching the system profile (no new generation).

## GC implications

- The profile dirs under `/nix/var/nix/profiles` are GC roots; deleting a
  generation link is what makes its closure collectable.
- `nix-collect-garbage -d` deletes *old profile generations* (root's system profile
  included → removes rollback targets) then unreachable store paths.
- `nix.gc.automatic` with `options = "--delete-older-than 7d"` (each host,
  `modules/common/update.nix`) keeps the last 7 days of generations; current
  generation never deleted, so the rollback target survives GC — but only while a
  previous generation younger than 7d, or protected by `configurationLimit`, exists.
- Hourly autoUpgrade mints a *new generation link* every run even when the store
  path is unchanged — important for anything keyed on a generation (this is exactly
  why the upgrade-health guard is keyed on the failed-unit set instead,
  `modules/common/upgradeHealth.nix:88-92`).

> CONTRADICTION (RESOLVED 2026-10-18): `modules/common/upgradeHealth.nix:100` called bare
> `nixos-rebuild rollback` (positional), while docs/adr/0007-upgrade-health-auto-rollback.md
> reported production rollback success. Both the classic man pages and the installed
> `nixos-rebuild-ng-26.11` **reject positional
> `rollback`** (`argument action: invalid choice: 'rollback'`, verified live
> 2026-10-17) — ng needs `nixos-rebuild --rollback switch`. Because the guard file
> is written *before* the rollback call, a failed rollback is not retried: under ng
> the unit notified once, wrote the guard, failed, never rebooted, and later runs
> refused with "already rolled back from this same set of failed units".
> **Fixed 2026-10-18**: line 100 now runs `${pkgs.nixos-rebuild}/bin/nixos-rebuild
> --rollback switch`. Keep this block as the forensic trail; the resolved form
> (or `test` to avoid a second profile creation) is the documented correct syntax.
