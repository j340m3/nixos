# Desktop + home-manager stack

Status: current (researched 2026-10-17)

How the desktop layer is wired in this repo: the home-manager tree, stylix
plumbing, per-host desktop environment matrix, the browser/editor configs,
fonts — plus the dead branches and the upstream 2026 state that matters.
Input plumbing mechanics live in concepts/nixos-flakes-module-system.md;
host births/storage in concepts/disko-provisioning.md.

## 1. Wiring graph: two ways to build the same home config

`home/` is ONE tree consumed from BOTH directions — so the same home
config is evaluated standalone *and* embedded in each host's NixOS eval,
producing user state that exists twice conceptually (module HM users get
their profile activated by `home-manager-$USER.service` on rebuild/boot
per sources/home-manager.md; the standalone `jeromeb` entry is rebuilt
manually):

| Path | Mechanism | Where |
|---|---|---|
| Standalone | `homeConfigurations."jeromeb" = home-manager.lib.homeManagerConfiguration` with `pkgs = import nixpkgs { system = "x86_64-linux"; … }`, `extraSpecialArgs = { inherit inputs; }`, `modules = [ ./home ]` | flake.nix:126-138 |
| Per-host module | `inputs.home-manager.nixosModules.home-manager` imported per host, then `home-manager.users.jeromeb = import <…>/home;` + `home-manager.extraSpecialArgs = { inherit inputs; }` + `home-manager.backupFileExtension = "hmbackup"` | lenny/jeromeb/default.nix:4,28-30; rex (via users/jeromeb.nix:24-26) |
| Commented out / aspirational | woody keeps an inline HM example in a block comment | woody/default.nix:162-175 |

- The input is `home-manager.url = "github:nix-community/home-manager/master"` with
  `inputs.nixpkgs.follows = "nixpkgs"` (flake.nix:19-20) — HM master
  tracking the same nixpkgs-unstable pin, the consistent pairing per
  home-manager's upgrading rule (sources/home-manager.md). Consequences:
  standalone rebuilds (`home-manager switch --flake .#jeromeb`,
  README.md:16) and host rebuilds must move roughly together.
- `nixpkgs.config.permittedInsecurePackages = [ "radicle-node-1.10.3" ]`
  is required **twice** — once for the standalone `pkgs` import
  (flake.nix:130-132) and once inside the HM module
  (home/default.nix:19-21, needed by the HM-owned nixpkgs import) —
  plus a third at modules/common/default.nix for system users.
- Neither `home-manager.useUserPackages` nor `useGlobalPkgs` is set
  anywhere → both default false (sources/home-manager.md): HM keeps its
  private pkgs instance and user packages stay in `~/.nix-profile`. Rex's
  commented block even kept a `# home-manager.useGlobalPkgs = true;`
  memory (rex/default.nix:152).
- Account/user facts: host-local user modules own accounts — lenny has
  `lilly` (lenny/lilly/default.nix:3-35, with nixos.tags `"lilly"` +
  system flatpak) and `jeromeb` (lenny/jeromeb/default.nix), every host
  importing modules/common also silently gets `donquezz`
  (modules/common/default.nix imports ../../users/donquezz.nix). There is
  **no `emelie` account** in the repo — she appears only as an MQTT
  radiator device ("Emelies Heizung", woody:395) and the jessie minecraft
  world owner (modules/minecraft-bedrock.nix:43-58).

## 2. What `home/` actually ships

All under the jeromeb tree; imported per users, not per host, so every
desktop above is themed the same way:

- `home/default.nix` — imports `inputs.stylix.homeModules.stylix`,
  `inputs.sops-nix.homeManagerModules.sops`, `./style.nix`, `./vscode.nix`,
  `./browser.nix`, `./accounts.nix`, `./xfce`; sets
  `home.stateVersion = "25.11"` (line 23; the comment records that
  commenting the line out once produced an error about the "latest"
  version — HM needs a real release identifier here),
  `programs.home-manager.enable = true`, messenger bundle
  (spotify/signal/telegram/element/radicle-desktop) and rbw as SSH agent
  (`SSH_AUTH_SOCK` at rbw's socket, home/default.nix:50-52).
- `home/style.nix` — stylix base: `stylix.enable`/`autoEnable = true`,
  scheme `catppuccin-frappe` from the tinted-schemes input
  (home/style.nix:15), VictorMono Nerd Font Mono monospace, Noto Color
  Emoji, **macOS cursor** (apple-cursor, size 36) and WhiteSur icons —
  see §4.
- `home/vscode.nix` — `programs.vscode` with
  `package = pkgs.vscodium`, `profiles.default.extensions` from
  `pkgs.vscode-extensions` (catppuccin theme+icons, eslint, prettier,
  markdownlint, elm-ls, mdx, nix-ide, path-intellisense) and a large
  `profiles.default.userSettings` incl. nil LSP + nixfmt (home/vscode.nix:12-118).
  Upstream: on HM 26.05+ `programs.vscode.package = pkgs.vscodium` warns —
  config is written to VS Code's `~/.vscode` paths while VSCodium reads
  `~/.config/VSCodium`; the migration is `programs.vscodium`
  (sources/home-manager.md). This is the top migration-ticket candidate.
- `home/browser.nix` — Firefox profile `personal` with
  `extensions.force = true` *and* a heavy `policies` block: reject-tracker
  cookies, fingerprinting/tracking-protection prefs, DuckDuckGo default
  engine, and `ExtensionSettings` force-installing uBlock Origin, Bitwarden,
  Privacy Badger, Tabliss, Consent-O-Matic, SponsorBlock straight from
  AMO install URLs (browser.nix:36-148; commit bc2ed94 pinned extensions
  through config). Also `xdg.mimeApps` defaults + `DEFAULT_BROWSER`/`BROWSER`
  session vars.
- `home/accounts.nix` — `accounts.email.{ rwth, gmail-privat }` with
  `thunderbird.profiles = [ "rwth" ]` on both (accounts.nix:1-51). Caveat:
  `programs.thunderbird.enable` is never set in the HM tree — thunderbird
  only exists as a system package (desktop-environments/xfce.nix:26), so
  the HM thunderbird profile wiring is effectively inert
  (sources/home-manager.md analog: HM account submodules activate through
  `programs.*.enable`).
- `home/xfce/default.nix` — HM-side xfce companion: gtk theme forced to
  WhiteSur-Dark (+ `GTK_THEME` env), `stylix.targets.xfce.enable = true`,
  gpg/gpg-agent, picom with rounded corners + exclusion list, rofi
  (launchpad theme forced).
- `home/kde/**` — **deleted 2026-10-18** (~30 files): it was a dormant/dead
  tree — `home/kde/default.nix` did `imports = mylib.scanPaths ./.;` with
  `mylib` never passed and **zero importers** anywhere; its `plasma.nix` still
  imported `<plasma-manager/modules>` via NIX_PATH (stale output name). The
  `plasma-manager` flake input was removed with it (`flake.nix` 2026-10-18) —
  both had survived the 2026-10-17 dead-code prune (d8a39b7). Reviving
  plasma-manager means re-adding the input and using
  `inputs.plasma-manager.homeModules.plasma-manager` (canonical output,
  `homeManagerModules` warns-deprecated — sources/plasma-manager.md).

## 3. Per-host desktop environment matrix

| Host | DE modules | Display manager | Notes (file) |
|---|---|---|---|
| lenny | `desktop-environments/xfce.nix` | lightdm + slick greeter | imported both at lenny/default.nix:31 and again in lenny/jeromeb/default.nix:4 (dedup'd by module system, smell); `services.xserver.enable` lenny/default.nix:87; k3s-free home laptop |
| rex | `desktop-environments/xfce.nix` | (same, via the module itself) | work VM; hosts it at rex/default.nix:19 (k3s + google-drive.nix removed 2026-10-18) |
| woody | `desktop-environments/kde.nix` | **none enabled** → xrdp-only Plasma | kde.nix:13-19 (sddm commented!); `services.xrdp.defaultWindowManager = "startplasma-x11"` woody:369-372; sources/nixpkgs-desktop-modules.md explains why plasma6 alone can't start a DM |
| zurg | GNOME (gdm) **+** Hyprland | gdm | `services.xserver.displayManager.gdm.enable` + gnome at zurg/default.nix:77-78, `programs.hyprland.enable` zurg/de.nix; stylix at **NixOS level** with `flexoki-light` scheme (zurg/terminal.nix:11-12) vs HM `catppuccin-frappe`; no home-manager on zurg at all |
| slinky | xfce | sddm + `autoLogin` user `j340m3`, `defaultSession = "xfce"` | slinky/default.nix:65-79; the only host actually following the wiki's plasma-style "enable DM + enable DE" pattern; hyprland deps installed but WMs commented |
| sid | WSL — no DE | none | `wsl.enable`, zed-editor (sid/default.nix, sid/editor.nix) |

`desktop-environments/xfce.nix` (107 lines) is the shared xfce profile:
~55 xfce/gtk apps + thunar with plugins, lightdm/slick, pipewire, gnome
keyring (`security.pam.services.gdm.enableGnomeKeyring = true;` at
xfce.nix:74 — reinstating a *gdm* PAM rule while no host runs gdm: harmless
copy-paste oddity), plus the `programs.xfconf.enable = true` workaround
citing nixpkgs#256428 (xfce-terminal keeps resetting its font otherwise,
xfce.nix:104-106). `desktop-environments/kde.nix` is only for woody: qt5ct
+ WhiteSur theming via `nixpkgs.config.qt5` and
`QT_QPA_PLATFORMTHEME=qt5ct` (interestingly *not* using stylix's qt
integration — watch out when stylix's Qt module and qt5ct collide,
  sources/stylix.md). README.md:32 still lists "mate" among the reusable
  profiles although `desktop-environments/mate.nix` was deleted 2026-10-17
  (d8a39b7).

## 4. Stylix in two directions (never both)

- HM standalone/per-host jeromeb: `inputs.stylix.homeModules.stylix`
  imported *inside* the HM config (home/default.nix:9) — no NixOS stylix
  on lenny or rex, so no HM/NixOS scheme inheritance confusion
  (issue-#1569 territory, sources/stylix.md). Targets used:
  `stylix.targets.firefox = { colorTheme.enable; profileNames }`
  (browser.nix:17-20, duplicated at style.nix:47 without colorTheme —
  two spots define the same target, drift risk) and
  `stylix.targets.xfce.enable = true` (home/xfce/default.nix:36).
- Zurg: `inputs.stylix.nixosModules.stylix` imported once
  (zurg/default.nix:14) with `stylix.enable` at NixOS level. Because zurg
  has no home-manager module *and* doesn't set
  `homeManagerIntegration.autoImport = false`, users and terminal styling
  are all NixOS-side (`homeManagerIntegration.followSystem` commented at
  zurg/default.nix — see rex/default.nix:150-151 for the same
  commented-out escape hatches).
- Ecosystem: stylix master still ships `nixosModules`/`homeModules` (plus
  darwin/nixOnDroid) and enables `enableReleaseChecks` for
  release-mismatch hygiene (sources/stylix.md). The pinned tinted-schemes
  rev (2026-07-27) serves both schemes this repo uses — checked that
  both exist at rev.

## 5. Fonts

- Modern option everywhere already: `fonts.packages` (never legacy
  `fonts.fonts`) — modules/fonts.nix:8, slinky/default.nix:136,
  zurg/fonts.nix:2 (sources/nixpkgs-desktop-modules.md for the rename
  state).
- `modules/fonts.nix` was **deleted 2026-10-18** (it had no importers — zurg
  ships its own local `./fonts.nix`; host-side fonts otherwise come from
  stylix + the plasma6 module defaults). The `fonts.packages` note below
  predates deletion and still documents the modern option name.
- HM side: fonts come from stylix
  (`stylix.fonts.monospace = pkgs.nerd-fonts.victor-mono...`, style.nix:17-34)
  → user profile + fontconfig config; system side zurg installs the same
  Nerd Font. The VictorMono name string must keep matching inside
  vscode.nix userSettings (`editor.fontFamily`, home/vscode.nix:51,53) —
  three places reference one font.
- plasma6 module itself drops noto-fonts + hack in `fonts.packages`
  (sources/nixpkgs-desktop-modules.md) — moot for woody's no-local-DM but
  part of its closure if revived.

## 6. Editor + browser duplication

- HM-editor vs system-editor coexist: slinky installs a
  `vscode-with-extensions.override { vscode = vscodium; ... }` wrapper at
  **system level** (modules/vscodium.nix:8-19), woody's jeromeb gets
  another such override plus `github-desktop` (woody:151-158) — while
  lenny/rex rely on HM's `programs.vscode`. The wrapper and HM module
  points differ (vscode-with-extensions writes to VSCodium's real dirs,
  HM `programs.vscode.package` doesn't) — quiet, functional inconsistency
  until HM switches to `programs.vscodium` everywhere.
- The woody system-level Firefox policies block is a near-verbatim copy
  of features from browser.nix policies against **firefox-esr**
  (woody:181-277): the only differences from browser.nix are ESR (no
  sponsorblock entry, no colorTheme/stylix block). Fine for a
  server-desktop, but any policy change must land in two files.

## 7. Upstream watchlist (2026 state)

- HM release cadence (26.05 stable, master tracks unstable; details in
  sources/home-manager.md): the changes that matter for this repo are
  `home-manager.backupFileExtension = "hmbackup"` (still working), the
  removal of the per-user shadow profile in 25.11 (module users' HM
  profiles now activate through the rebuild only) and the vscodium
  fork-module split.
- Plasma: 6.6 in unstable since 2026-02, and the new
  `services.displayManager.plasma-login-manager` module is the
  system-level complement to plasma-manager's "not supported: Plasma
  Login" boundary (sources/plasma-manager.md). If woody ever wants a
  local KDE login, that's the modern first line, not sddm.
- SDDM: unchanged experimental wayland; weston/kwin greeter compositor;
  don't follow old blog snippets on `services.xserver.displayManager.sddm.*`
  paths (all renamed to `services.displayManager.sddm.*`).
- Non-goal warnings for plasma-manager adoption: real-time updates need a
  relogin; `Ctrl+Alt+T`/print hotkeys can't be bound (#109/#136);
  `overrideConfig = true` wipes KDE config files on each HM activation —
  keep `false` (current dormant behavior) unless full declarative loudness
  is wanted.

## 8. Related older pages

- Input/follows mechanics incl. plasma-manager's chain:
  concepts/nixos-flakes-module-system.md (its §"plasma-manager" mention is
  about the flake plumbing, not the dead home tree).
- Zurg hardware/gaming/llm detail is out of scope here (peer agent owns
  it); zurg appears above only for its desktop-side choices.
