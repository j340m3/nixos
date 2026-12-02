# oom-hardware (j340m3 fork) + uConsole NixOS ecosystem

Status: current (researched 2026-10-17)

Upstream root: **robertjakub/oom-hardware** — "NixOS profiles to optimize
settings for oom's hardware" (oom = the uConsole owner the profiles were
written for; credits ClockworkPi, nvmd/nixos-raspberrypi,
nixos-uconsole). Repo input is a **personal fork**:
`oom-hardware.url = "github:j340m3/oom-hardware"` (flake.nix:49-53) with
`inputs.nixpkgs.follows` and `inputs.nixos-hardware.follows` (both pinned
to the flake's own copies — follows mechanics in
concepts/nixos-flakes-module-system.md). Locked rev `c65c261` ≈ 2025-09-02
(flake.lock:800-822). Consumed only by `slinky`.

## What the pinned fork contains (old layout)

Top dirs: `cm4/`, `deskpi/`, `raspberry-pi/`, `uconsole/`
(fork default branch main). The repo consumes it **by subpath import**,
not via nixosModules (hosts/graphical/slinky/default.nix:19-22):

- `${...}/uconsole/kernel` — uConsole kernel module
- `${...}/raspberry-pi/overlays` + `/apply-overlays` — DT overlay plumbing
- `${...}/uconsole/module-4g.nix` — 4G modem module
- `${...}/raspberry-pi/packages/rpi-utils` — callPackage'd for
  `vcgencmd` etc. (slinky/uConsole.nix:9)

Why subpaths and not the module: the top-level uconsole module "still
sets `hardware.raspberry-pi.4.dwc2`, which nixos-hardware removed"
(slinky/default.nix:17-18 comment). Modern nixos-hardware does dwc2 via
the firmware `config.txt` overlay instead (raspberry-pi README, "DWC2
USB controller" section) — which slinky/uConsole.nix:53-62 replicates
(`settings.cm4.otg_mode = null` + `deviceTreeOverlays.cm4 = [{ dwc2.dr_mode = "host"; }]`).

## Upstream drift (watch item)

Current upstream `devel` (commits through 2026-01-02) has restructured to
`modules/`, `pkgs/`, `lib/`, `overlays/` with a documented
`nixosModules.uc.{kernel,configtxt,sleep,module-4g}` API, CM5 support
(`kernel.nix` changes 2026-01-02 "consistent with Artur's
[nixos-uconsole] work") and image outputs `.#uCimages.cm4|cm5`. The
pinned fork still exists in the old layout, so the repo imports keep
working, but `nix flake update` of oom-hardware would not be drop-in.

## uConsole ecosystem state 2026

- **nixos-uconsole/nixos-uconsole** (created 2025-12-31, MIT): prebuilt
  CM4 img.zst releases (CM5 experimental), `nixos-uconsole.lib.mkUConsoleSystem`
  flake helper; kernel patches for CWU50 5" 720x1280 DSI display, AXP228
  PMIC, OCP8178 backlight, audio routing. Credits robertjakub for the
  kernel patches/4G module — i.e. same patch lineage as oom-hardware.
- **voidcontext/nixos-uconsole** (2024): older CM4 module + SD images with
  cross-build variants (`*-cross-build` offloaded kernels).
- Binary cache used by slinky: `https://cache-nix.project2.xyz/uconsole`
  (slinky/local.nix:12-23) — a community uConsole kernel cache, plus
  cache.chaotic.cx.
- Bootstrap is still **flash an SD card** (out-of-tree image or manual);
  no built-in uConsole sd-image in the pinned fork log path this repo
  uses, and slinky's filesystems (ext4 root by fixed UUID +
  `/boot/firmware` vfat) match the flashed-SD reality
  (slinky/hardware-configuration.nix:21-35).
