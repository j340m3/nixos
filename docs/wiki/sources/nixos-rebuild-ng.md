# Source: nixos-rebuild-ng — the rewrite, and rebuild-verb semantics

`status: current (researched 2026-10-17)`

## Adoption timeline (verified from release notes + package metadata)

- 25.05 (2025-05): `nixos-rebuild-ng` (Python, by Nick Cao) introduced as opt-in via
  `system.rebuild.enableNg`; `nixos-rebuild build-image` subcommand added
  (nixpkgs release notes, rl-2505.section.md).
- 25.11 (released 2025-11-30): `nixos-rebuild-ng` **enabled by default**
  (`system.rebuild.enableNg=true`); a 26.05 removal of the option is expected
  (rl-2511.section.md; Discourse "NixOS 25.11 released").
- Current nixpkgs master: the bash implementation is **removed** (its source now
  404s; release notes: "The Bash implementation of the nixos-rebuild program is
  removed. All switchable systems now use the Python rewrite."), and
  `pkgs.nixos-rebuild = nixos-rebuild-ng` (pkgs/top-level/aliases.nix line 1925,
  "Added 2025-12-02").
- Rust `switch-to-configuration` is the only one since 25.11; Perl impl removed.

## Sources

- Package + source: https://github.com/NixOS/nixpkgs/tree/master/pkgs/by-name/ni/nixos-rebuild-ng
  (`src/nixos_rebuild/{services.py,models.py,nix.py,__init__.py}`, README).
- Classic man page (still describes the verbs/flags): https://www.mankier.com/8/nixos-rebuild
- Official NixOS wiki: https://wiki.nixos.org/wiki/Nixos-rebuild
- Rebuild-ng flags summary (incl. `--use-remote-sudo` = deprecated alias of
  `--elevate=sudo`, `--elevate=run0`, `--ask-elevate-password`):
  https://zemdregon.github.io/nix-docs/09-nixos/operations/remote-deploy/

## Rebuild-verb semantics verified from src/nixos_rebuild/services.py (master, 2026-10-17)

- `switch`/`boot` (non-rollback): `nix.set_profile` (`nix-env -p
  /nix/var/nix/profiles/system --set <toplevel>`) **then**
  `$out/bin/switch-to-configuration switch|boot` — profile registration and
  boot-default update happen even for remote targets (target commands via SSH).
- `test`/`dry-activate`: `switch-to-configuration` only — **no profile set**: the
  activated system is invisible to `list-generations` and not boot-default.
- `build`: evaluate + build only, print the toplevel path.
- `--rollback`: `nix.rollback` runs `nix-env --rollback -p <profile>` (switch/boot)
  or picks the previous generation as a temporary profile (test/build) — nix.py
  line ~632. **Rollback is a flag, never a positional action.**
- `--target-host` copies the closure (nix-copy-closure equivalent) and runs remote
  commands via SSH; `--build-host` builds remotely and copies back; both assignable
  to different hosts at once.
- `switch|boot|test|dry-activate` activation runs inside `systemd-run --wait`
  (`SWITCH_TO_CONFIGURATION_CMD_PREFIX`, nix.py:39-42) so a lost TTY/network
  disconnect cannot kill an ongoing switch; skipped if no `/run/systemd/system` or
  `NIXOS_REBUILD_NO_SYSTEMD_RUN` is set — applies to remote targets too (behavior
  carried over from the bash script, GitHub issue 39118).
- ng does not allocate a TTY for remote sudo; use `--ask-elevate-password` to feed
  the password via stdin.

Consumer pages: `concepts/nixos-generations-activation.md`,
`concepts/nixos-rollout-automation.md`.
