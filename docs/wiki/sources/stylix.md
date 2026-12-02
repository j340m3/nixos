# Source: nix-community/stylix

Status: current (researched 2026-10-17)

Digest of the stylix master README, `doc/src/configuration.md`, the HM
platform option pages (nix-community.github.io/stylix), master
`flake/modules.nix`, and issue #1569. Repo lock: `flake.lock` node
`stylix` rev `2856c4c6a845b9bec98828ef197abe176e4806bb` (2026-10-09).

## What it is + platform modules

Stylix themes NixOS / home-manager / nix-darwin / nix-on-droid with base16
color schemes, wallpapers, fonts, cursors and icons over ~70 application
targets. Master `flake/modules.nix` exports:

- `nixosModules.stylix` (also `default`) — and it **auto-injects the
  home-manager module** via `homeManagerIntegration.module =
  self.homeModules.stylix`, i.e. when enabled in a NixOS config that also
  has home-manager, per-user theming comes for free.
- `homeModules.stylix` — standalone HM usage (what this repo's
  `home/default.nix:9` imports).
- `darwinModules.stylix`, `nixOnDroidModules.stylix` similarly.

The underlying scheme engine is `base16` (input dependency); no top-level
flattening, stylix remains one flake with flake-parts.

## Key options (doc/src/configuration.md)

- `stylix.enable = true` gates everything — with `false`, "all theming is
  disabled and all other options are ignored".
- `stylix.autoEnable` (default true) turns on each target automatically
  when the target's module is enabled (e.g. `programs.firefox.enable`).
  Note: autoEnable keys off module enablement (`programs.<x>.enable`),
  NOT `environment.systemPackages` membership — apps installed only as
  plain packages are dropped/can be forced with an explicit target enable.
- `stylix.base16Scheme` accepts a path / YAML string / attrset; schemes
  come from tinted-theming (this repo pins `github:tinted-theming/schemes`
  as `flake = false`, `flake.nix:65-68`).
- `stylix.targets.<name>.{ enable, ... }` opts targets in/out per target;
  target enable options differ between HM and NixOS context (some exist
  only on one side).
- `stylix.homeManagerIntegration.autoImport` (remove the auto-injected HM
  module) and `.followSystem` (share scheme/theming values from the NixOS
  module). These two remain the knobs users comment out (`home/default.nix:24-25`,
  `rex/default.nix:150-151`) when testing conflicts.
- `stylix.enableReleaseChecks`: option that checks the **stylix release
  against the releases of the HM/NixOS it is embedded in** — the
  version-mismatch guard analog to home-manager's branch-matching rule.

## Version mismatch / 2025 breaking change

Issue #1569 (2025-07, "intentional breaking change"): configuring stylix
*through home-manager* while the NixOS module is merely imported (but
`stylix.enable` unset/false at the NixOS level) is no longer supported —
options no longer reach `home-manager.users.<user>.stylix`. Fixes are:
enable stylix (and let it inject HM modules) at NixOS level, or import
`homeModules.stylix` and migrate HM-side config fully into HM.

Special-cased behavior: if the wallpaper is set inside an HM configuration,
HM stops inheriting the color scheme from the NixOS module (documented in
configuration.md) — relevant when mixing NixOS-level and HM-level stylix.

## Relation to tinted-theming/schemes

Upstream `tinted-theming/schemes` repository holds base16+base24 scheme
YAMLs in one repo (since spec 0.10/0.11, when base16 was forked from
Chris Kempson's account). The two schemes this repo references exist at
the pinned rev: `base16/catppuccin-frappe.yaml` (home/style.nix:15) and
`base16/flexoki-light.yaml` (zurg/terminal.nix:12). Style note: stylix
also accepts `pkgs.base16-schemes` snapshots; the flake=false input keeps
scheme selection decoupled from nixpkgs.

Cited pages: master README.md; master doc/src/configuration.md;
nix-community.github.io/stylix options (home_manager platform page,
qt module page); master flake/modules.nix (raw fetch); issue #1569;
tinted-theming/schemes README (master).
