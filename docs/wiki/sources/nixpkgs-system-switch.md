# Source: NixOS manual — what a system switch does

`status: current (researched 2026-10-17)`

Upstream manual chapters in nixpkgs (`nixos/doc/manual/development/`), fetched from
master 2026-10-17:

- `what-happens-during-a-system-switch.chapter.md` — https://github.com/NixOS/nixpkgs/blob/master/nixos/doc/manual/development/what-happens-during-a-system-switch.chapter.md
- `unit-handling.section.md` — https://github.com/NixOS/nixpkgs/blob/master/nixos/doc/manual/development/unit-handling.section.md

## Facts

- `nixos-rebuild` (and every deployment tool) delegates to
  `$out/bin/switch-to-configuration` inside the built system, called with `switch`,
  `test`, `boot`, or `dry-activate` ("What happens during a system switch").
- For `switch`/`boot` the boot loader is updated first (new config becomes next-boot
  default), then `/nix/store` is synced to disk unless `NIXOS_NO_SYNC=1`.
- For `switch`/`test`, STC diffs the *running* system (systemd state + `/etc/fstab`
  mounts/swaps) against the new configuration and generates actions; `dry-activate`
  prints what `test` would do.
- Action order is fixed: stop units → run `$out/activate` → (units the activation
  script queued) → `daemon-reexec` if needed → `reset-failed` → `daemon-reload` →
  user `daemon-reload` → `restart sysinit-reactivation.target` → reload units →
  restart units → start units → report failed/newly-started units.
- Unit-diff rules (unit-handling): unit files are compared by parsed content.
  Removed unit = stop unless `X-StopOnRemoval=false`. Changed unit = restart, except
  `.path`/`.slice` (ignored), `.mount` options-only (reload), `.socket` (ignored), or
  units setting `X-ReloadIfChanged` (reload). `X-RestartIfChanged=false` skips the
  restart. `X-StopIfChanged=true` (default for services) means stop-then-start rather
  than restart — the new unit never runs in the old environment.
- `sysinit-reactivation.target` orders restarts of early (pre-`sysinit.target`)
  units during a switch.
- As of NixOS 25.11, switch-to-configuration is the Rust rewrite only (Perl impl
  removed; `system.switch.enableNg` retired) — nixpkgs release notes
  (rl-2511.section.md).

Consumer pages: `concepts/nixos-generations-activation.md`,
`concepts/nixos-rollout-automation.md`.
