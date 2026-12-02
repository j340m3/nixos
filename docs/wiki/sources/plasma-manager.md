# Source: nix-community/plasma-manager

Status: current (researched 2026-10-17)

Digest of the trunk README and trunk `flake.nix` of
github.com/nix-community/plasma-manager, plus two known-issue citations.
Repo lock for this repo: `flake.lock` node `plasma-manager` rev
`a19a2a029fa180911bd89c554dca1616e10f4c1d` (trunk, last commit 2026-08-03).

## What it is

Home-manager modules to configure KDE Plasma from Nix
(`programs.plasma.{ workspace, kwin, panels, shortcuts, input, fonts,
window-rules, session, krunner, kscreenlocker, spectacle, apps, files, desktop, hotkeys }`).
It supports both Plasma 5 and Plasma 6:

- `trunk` branch = focus on Plasma 6; recommended when running Plasma 6.
- `plasma-5` branch = the more compatible choice for Plasma 5, may lag in
  features.
- Default flake URL (`github:nix-community/plasma-manager`) follows trunk.

## Known limits (per README)

Not well supported yet:

- Real-time config updates — logout/login is needed to see changes.
- High-level-module output from `rc2nix` (it often falls back to the
  low-level `files` module).
- Keybindings for some combos (`Ctrl+Alt+T`, `Print`) won't bind —
  tracked in issues #109 and #136.

Not supported on principle:

- Plasma Login (login screen itself) — needs root, not suited to a
  home-manager module. (Nixpkgs now ships the system-side counterpart:
  `services.displayManager.plasma-login-manager`, added 2026-01 with the
  Plasma 6.6 update — see sources/nixpkgs-desktop-modules.md.)

## Declarativity semantics

- Default ("mutable") mode: plasma-manager writes only the settings you
  specify into KDE config files and leaves everything else alone —
  settings made outside plasma-manager persist, so different machines can
  drift.
- `programs.plasma.overrideConfig = true` makes it fully declarative but
  **deletes all KDE config files on every home-manager activation** and
  regenerates them — back up KDE state before enabling. (The repo's
  dormant `home/kde/plasma.nix` never sets overrideConfig.)
- `rc2nix` (run via `nix run github:nix-community/plasma-manager`)
  translates current KDE config files into Nix for migration.

## Flake output naming changed

Trunk `flake.nix` exports `homeModules.plasma-manager`; the legacy
`homeManagerModules` output still exists but is wrapped in
`lib.warn "plasma-manager: homeManagerModules has been renamed to
homeModules"`.

## Wiring note for this repo

`flake.nix:23-27` declares the input with
`inputs.nixpkgs.follows = "nixpkgs"` and
`inputs.home-manager.follows = "home-manager"` so plasma-manager's bundled
nixpkgs/HM never diverge from the repo's. But the active home config
(`home/default.nix`) never imports it; the only reference is a dormant
`home/kde/plasma.nix` using the old `<plasma-manager/modules>` NIX_PATH
import — see concepts/desktop-home-manager-stack.md.

Cited pages: trunk README.md (raw.githubusercontent.com, 2026-10 fetch);
trunk flake.nix; plasma-manager issues #109, #136 (referenced by README).
