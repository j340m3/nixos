# Source: nix-community/home-manager

Status: current (researched 2026-10-17)

Digest of the home-manager README (master), release notes 25.05/25.11, the
"upgrading" page, the NixOS-module option pages, and the current
`modules/programs/vscode` + `modules/programs/firefox` option source.

## Release model + version pinning

- Master tracks `nixpkgs-unstable`; stable users use `release-<NixOS
  release>` branches (e.g. `release-26.05`), which get fixes but rarely new
  modules (README, "Releases").
- Current stable is **26.05** ("The 26.05 release branch became stable in
  May, 2026"); 25.11 became stable 2025-11; 25.05 in 2025-05 (release notes).
- Upgrading page: **match the HM branch to the Nixpkgs branch used by your
  config** — `master` only when following `nixpkgs-unstable`. This repo
  (nixpkgs-unstable + HM master, both pinned by
  `flake.nix:12,19-20`) is in the consistent combination.

## Release-note highlights since 25.05

- 25.05: `systemd.user.startServices` defaults to `true` (services
  auto-restart on activation); the `"legacy"` alternative was removed and
  now eval-errors. HM test suite moved out of the main flake into
  `tests/`.
- 25.11: with the NixOS/nix-darwin **module** usage, the per-user "shadow
  profile" is no longer created (restore with
  `home-manager.enableLegacyProfileManagement = true`, likely deprecated
  later). New `home-manager.minimal` option imports only the base modules
  (faster eval). `home-manager switch --rollback` and
  `--specialisation NAME` added, mirroring `nixos-rebuild`.

## NixOS-module usage facts

From the unstable manual (`options/nixos/home-manager.html`) and
`nixos/common.nix` source:

- `home-manager.useUserPackages` and `home-manager.useGlobalPkgs` are still
  plain `mkEnableOption` — **default `false`** as of 26.05/unstable ("may
  become the default value in the future" docs notwithstanding).
  `useGlobalPkgs = true` disables the HM `nixpkgs.*` options — set
  overlays/config at system level then.
- `home-manager.users.<name>` receives module args
  `{ lib, pkgs, osConfig, osClass, modulesPath, ... }` plus
  `extraSpecialArgs` (`osConfig` is the NixOS configuration).
- Module-installed HM activates at boot and on rebuilds through the system
  service `home-manager-$USER.service`
  (`home-manager.startAsUserService = true` switches to the user's own
  systemd scope).
- `home-manager.backupFileExtension = "<ext>"` backs up colliding dotfiles
  at activation instead of failing.

## programs.vscode — fork module split (the big 26.05-era change)

From `modules/programs/vscode/default.nix` (master) and the option pages:

- VSCode **forks got dedicated modules**:
  `programs.vscodium`, `programs.cursor`, `programs.windsurf`,
  `programs.kiro`, `programs.antigravity`, `programs.positron`. The`
  programs.vscode.pname` option was removed (`mkRemovedOptionModule`),
  present since **release-26.05**.
- Setting `programs.vscode.package = pkgs.vscodium` still evaluates but
  emits a **warning**: `programs.vscode` now always writes to Visual Studio
  Code's paths (`~/.vscode`, `Code/User`), which a VSCodium install
  (different config dirs) will not read. Migrate to `programs.vscodium`.
- In master the old flat options
  (`userSettings`, `extensions`, `keybindings`, `enableUpdateCheck`, ...)
  are removed (`mkRemovedOptionModule`) — in 26.05 they are
  renamed to `programs.vscode.profiles.default.*`. The correct modern
  shape is `programs.vscode.profiles.<name>.{ userSettings, extensions,
  keybindings, ... }`.
- `programs.vscode.mutableExtensionsDir` (default
  `(removeAttrs config.programs.vscode.profiles [ "default" ]) == { }`,
  i.e. `true` when only the `default` profile exists) controls whether
  extensions can be installed/updated by the editor at runtime; it is
  mutually exclusive with `profiles`. HM issue #7880 (open, 2025-09): with
  `mutableExtensionsDir = false`, extensions declared under
  `profiles.default.extensions` may not install.

## programs.firefox — policies + declarative extensions

From the option pages:

- `programs.firefox.policies` = raw Mozilla-enterprise policy attrset
  (linked policy-templates list) applied system-wide for that user's
  Firefox — this is where ExtensionSettings/install_url declarations live.
- New-style per-profile extensions:
  `programs.firefox.profiles.<name>.extensions.{ packages, settings,
  force }` — `packages` come typically from
  `pkgs.nur.repos.rycee.firefox-addons`; extension state can be set
  declaratively via `extensions.settings.<id>.settings`; `force = true`
  overrides previous per-profile extension setup.
- `programs.firefox.profiles.<name>.extensions.packages` still needs
  `"extensions.autoDisableScopes" = 0;` in profile settings for
  auto-enable; the docs carry an explicit **impermanence warning**:
  persisting the `extensions` directory alone does not keep extension
  UUIDs/logins/localStorage — persist the whole profile state.
- `programs.firefox.globalExtensions`, `languagePacks`, `search`,
  `bookmarks`, `handlers`, `userChrome`/`userContent` round out the
  module.

## xsession / xresources status

`modules/modules.nix` on master still ships `./xresources.nix` and
`./xsession.nix` (the HM-owned X startup session machinery) — not removed;
the repo's home config deliberately avoids both (no HM-managed X session;
the NixOS display manager owns session startup).

Cited pages: master README.md; `release-notes/rl-2505.html`;
`release-notes/rl-2511.html`; `usage/upgrading.html` (unstable manual);
`options/nixos/home-manager.html` (unstable manual);
github.com/nix-community/home-manager master
`modules/programs/vscode/default.nix`, `nixos/common.nix`;
option page `options/home-manager/programs/vscode.html`;
`options/home-manager/programs/firefox.html`; issue #7880.
