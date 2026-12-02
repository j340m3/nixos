# Source: nixpkgs desktop display stack (plasma6, sddm, plasma-login-manager, fonts)

Status: current (researched 2026-10-17)

Digest of nixpkgs module sources read on 2026-10-17 (raw fetches, mostly
`nixos-unstable` apart from the branch comparisons) plus the NixOS manual
x-windows chapter and official NixOS wiki KDE page.

## services.desktopManager.plasma6 does NOT enable a display manager

Read against release-24.11, release-25.05 and nixos-unstable
(`nixos/modules/services/desktop-managers/plasma6.nix`):

- `services.desktopManager.plasma6.enable = true` sets
  `services.displayManager.defaultSession`, registers the session
  packages, *and* configures `services.displayManager.sddm` **defaults**
  (package `kdePackages.sddm`, theme `breeze`, `wayland = mkDefault {
  enable = true; compositor = "kwin"; }`, extraPackages) — across all
  three branches.
- It does **NOT** set `services.displayManager.sddm.enable = mkDefault
  true`. Verified by reading the three module sources: the `sddm`
  attribute-set assignment never touches `enable`.
- Consequence: a host enabling plasma6 must still enable SDDM (or another
  DM) explicitly, or no `display-manager.service` is generated at all.
  The official NixOS wiki "KDE Plasma" page matches this: its recipe sets
  `services.displayManager.sddm.enable = true;` AND
  `services.desktopManager.plasma6.enable = true;`.

> CONTRADICTION: older third-party guides (and cargo-culted snippets in
> some configs) treat `services.desktopManager.plasma6.enable = true` as
> self-sufficient, assuming SDDM comes with it. Verified false for 24.11 →
> unstable. In THIS repo, `desktop-environments/kde.nix` (used by woody)
> enables plasma6 with `displayManager.sddm.enable` commented out and no
> other display manager — woody therefore has no local KDE login session;
> it reaches Plasma only via `services.xrdp` with
> `defaultWindowManager = "startplasma-x11"` (woody/default.nix:369-372).

Other plasma6 module facts (unstable): re-raw path moved from
`services/xserver/desktop-managers/plasma6.nix` to
`services/desktop-managers/plasma6.nix` with renames
(`services.xserver.desktopManager.plasma6.*` →
`services.desktopManager.plasma6.*`, incl. `enableQt5Integration`, default
now `true`). It installs Noto+Hack fonts via `fonts.packages`, sets
`programs.dconf.enable`, `programs.firefox.nativeMessagingHosts` (plasma
browser integration), PAM kwallet wiring, and asserts nothing about
display managers.

## Plasma 6.6 + brand-new plasma-login-manager module (2026)

PR NixOS/nixpkgs#479797 ("kdePackages: Plasma 6.5.5 -> 6.6", merged
2026-02-17 by K900) added in Jan-Feb 2026:

- `kdePackages` bumped to Plasma 6.6 in unstable.
- New module `nixos/modules/services/display-managers/plasma-login-manager.nix`
  (`services.displayManager.plasma-login-manager.{ enable, package,
  settings }`, `man plasmalogin.conf`) — KDE's own login manager finally
  usable from NixOS; the installation CD, `profiles/graphical` and
  per-DE guidance now use it alongside sddm.

## SDDM module facts (unstable sddm.nix)

- `services.displayManager.sddm.wayland.enable` is still labeled
  "experimental Wayland support"; greeter compositor choice `weston`
  (default) or `kwin`; needs `services.xserver.enable` OR
  `sddm.wayland.enable = true` (module assertion).
- Old location paths were renamed: `services.xserver.displayManager.sddm.*
  → services.displayManager.sddm.*` (incl. `wayland.enable`,
  `settings`, `theme`, `package`); `sddm.extraConfig` removed in favor of
  `services.displayManager.sddm.settings` (freeform INI);
  `sddm.themes` removed — set `sddm.package` instead.
- Top-level `services.displayManager.{ enable, autoLogin, defaultSession,
  generic }` are where the shared display-manager options now live
  (MyNixOS/nixpkgs module tree), with `autoLogin.user` renamed off sddm.
- SDDM PAM services were rewritten to the modern `utils.pam.*` rule
  format; auto-login requires `services.displayManager.defaultSession`
  (assertion).

## services.xserver / display-manager migration state (manual)

NixOS manual x-windows chapter (unstable) confirms the current shape:
`services.xserver.enable` for X11; DEs at
`services.desktopManager.plasma6.enable`,
`services.desktopManager.gnome.enable`,
`services.xserver.desktopManager.xfce.enable`,
`services.xserver.desktopManager.mate.enable`; display managers at
`services.displayManager.{ sddm, gdm }.enable`; xkb via
`services.xserver.xkb.layout/variant`; LightDM remains the historical
default when no DM is chosen. LightDM is X11-only (`services.xserver.displayManager.lightdm.enable = true` + a greeter such as
`greeters.slick`); docs warn LightDM relies on X11.

## fonts option family

`nixos/modules/config/fonts/packages.nix` (unstable):

- `fonts.fonts` → `fonts.packages` via `mkRenamedOptionModule`;
  `fonts.enableDefaultFonts` → `fonts.enableDefaultPackages`;
  `fonts.enableCoreFonts` removed ("Use fonts.packages = [ pkgs.corefonts ]
  instead"). Modern usage `fonts.packages = with pkgs; [...]` is the only
  non-deprecated form (this repo complies: modules/fonts.nix:8,
  slinky/default.nix:136, zurg/fonts.nix:2).

Cited: nixpkgs master/plasma6.nix + release-24.11/release-25.05 copies
(raw fetches, read 2026-10-17); nixpkgs unstable sddm.nix +
plasma-login-manager.nix; PR #479797 (github, merged 2026-02-17); NixOS
manual x-windows.chapter.md (unstable); official wiki nixos.org/w/KDE_Plasma;
nixpkgs unstable config/fonts/packages.nix; wiki.nixos.org/wiki/LightDM.
