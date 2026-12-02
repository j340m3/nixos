# Source: Nix manual — Remote Builds (distributed builds)

`status: current (researched 2026-10-17)`

Nix reference manual, "Remote Builds" chapter (Nix 2.34 docs, fetched 2026-10-17):
https://nixos.org/manual/nix/stable/advanced-topics/distributed-builds

## Facts

- Forwarding builds requires, on the remote machine: Nix installed, sshd running,
  local machine's public SSH key in `/etc/ssh/authorized_keys.d/<username>`, and the
  SSH username listed in `trusted-users` in `nix.conf`.
- Test connectivity: `nix store info --store ssh://username@mac` (key via
  `?ssh-key=` query param or agent). Key must be passphrase-less: in multi-user
  installs the Nix daemon performs remote builds and cannot prompt.
- The daemon's user (root) needs the SSH access; check from `sudo su`.
- Builder list: `--builders` on the command line, `builders =` in nix.conf (restart
  daemon after edit), or an included file: `builders = @/etc/nix/machines` (the
  default location).
- Remote builds also give semi-transparent cross-platform builds when a machine for
  the needed `system` is available.
- Related: `nixos-rebuild --use-substitutes` adds it to each `nix-copy-closure`
  invocation (`man nixos-rebuild`).

## Companion facts

- NixOS wiki, *nixos-rebuild* (official wiki.nixos.org, fetched 2026-10-17): remote
  rebuild errors `error: cannot add path '/nix/store/...' because it lacks a
  signature by a trusted key` are fixed by adding the requesting user to
  `nix.settings.trusted-users` — equivalent to root power (Nix manual warning).
- https://wiki.nixos.org/wiki/Nixos-rebuild covers `--build-host` (build elsewhere,
  copy back), `--target-host` (build local, execute remotely), both combinable with
  different hosts, and `--use-remote-sudo` for non-root remote deployment.

Consumer: `concepts/nixos-rollout-automation.md`.
