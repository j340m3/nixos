---
title: Nix release cadence — nixos-unstable, Nix 2.19 lock-file changes, autoUpgrade module
url: https://github.com/NixOS/nix/issues/14653 + https://github.com/NixOS/nixpkgs/blob/master/nixos/modules/tasks/auto-upgrade.nix + https://github.com/NixOS/infra/blob/main/channels.nix
kind: primary
accessed: 2026-10-17
---

# Lock-file semantics & autoUpgrade facts (Nix + nixpkgs)

Channel status (NixOS infra `channels.nix`):
`nixos-unstable` = rolling (`nixos/unstable/tested`);
`nixos-26.05` = **stable** (current, "Yarara", released 2026-05-30);
`nixos-25.11` = **unmaintained**. Unstable now tracks the
26.11 "Zokor" cycle (26.11-pre tag, release-manager announcement
2026-10-12).

- `nix flake lock` **only creates the lock file / adds missing inputs,
  never updates existing ones**; `nix flake update` (optionally with input
  names) does the updating (Nix PR #8817, landed in 2.19).
- `--update-input` / `--recreate-lock-file` are deprecated aliases
  (Nix 2.19+; kept per Edolstra 2025-12, Nix issue #14653); replacements:
  `nix flake update`, `--no-write-lock-file`.
- A gitignored `flake.lock` is why Nix force-`git add`s it on write
  (issue #5810, "fixed" in 2.x by making `--no-write-lock-file` the
  workaround); flag ordering matters in `nixos-rebuild` invocations.
- `nixos/modules/tasks/auto-upgrade.nix` (`system.autoUpgrade`):
  - `flake` (null-or-str) = the flake URI to build, disables `channel`.
  - flags default: when flake set → `[ "--refresh" "--flake ${cfg.flake}" ]`
    plus `--upgrade` unless `upgrade = false`.
  - `allowReboot`, `randomizedDelaySec`, `rebootWindow`, `operation`
    (`switch`/`boot`) are all module options.
- Fleet patterns (NixOS wiki "Automatic system upgrades" + Discourse):
  `--commit-lock-file` pushes pinning into git; `--no-write-lock-file` +
  a gitignored lock = fully floating, re-resolves refs each rebuild
  (the ADR-0003 pattern).
