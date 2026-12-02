---
title: not-os — cleverca22's NixOS-module-system OS generator
url: https://github.com/cleverca22/not-os
kind: primary
accessed: 2026-10-19
---

# not-os — cleverca22 (Michael Bishop), NixOS-module-system OS generator

## What it is

- Self-description (README): "a small experimental OS I wrote for embedded
  situations, it is based heavily on NixOS, but compiles down to a kernel,
  initrd, and a **48 MB squashfs**" (GitHub description says 47 MB squashfs).
  **runit**-based (init/supervision scripts hand-rolled in `runit.nix`),
  coreutils userland, MIT license.
- Of the three surveyed NixOS-adjacent projects this is the closest to
  NixOS machinery: it *evaluates* with the genuine NixOS module system.
- Author: **Michael Bishop** (cleverca22 on GitHub, "clever" on IRC);
  noteed.com hosts a walkthrough docs site (by Võ Minh Thu, 2017–2022).
- Deployment shapes built upstream: QEMU (`runvm`), Raspberry-Pi/large-Pi
  kernels, zynq (ARM FPGA SoC) images — and cloud: `ext4`/`raw`/`qcow2`
  outputs; noteed documents building a Digital Ocean custom image
  (`make-qcow2.sh`, needs sudo/losetup; DO wants EXT4 + cloud-init `config-2`
  drive; dhcpcd without af_packet module caveat).
- Notable production descendant: **vpsadminos** (vpsFree.cz, NixOS+not-os
  based host for LXC system containers, in production) — evidence the core
  approach can run real servers, though vpsadminos is a container-host OS,
  not a minimality play.

## Maturity / activity as of 2026

- 1021 stars, 43 forks, **129 commits total**, last push **2026-07-06**.
  Sporadic personal project. No releases (README points to a Hydra jobset —
  `hydra.angeldsis.com` — auto-building not-os against **nixos-unstable**
  with QEMU boot tests). "small experimental" framing is load-bearing.

## Footprint

- README number: **47–48 MB read-only squashfs** plus kernel and initrd
  (unsized there). The rootfs contains the `system.build.toplevel` closure
  plus a registration file; boot runs `nix-store --load-db` from a runit
  script. `outputs.ext4` also exists for cloud images.
- Compared to the ~2.4 GiB dieted-NixOS closure: the base image is ~50–100×
  smaller — but the price is that almost nothing ships installed.

## Module reuse — ordinary NixOS modules? Partial, weaker than it looks

- `default.nix` builds with `pkgs.lib.evalModules` over a 12-module base
  set: own `base.nix`/`system-path`/`stage-1`/`stage-2`/`runit`/`ipxe`/`systemd-compat`
  plus **seven real nixpkgs nixos modules** (`system/etc/etc.nix`,
  `system/activation/activation-script.nix`, `misc/nixpkgs.nix`,
  `system/boot/kernel.nix`, `misc/assertions.nix`, `misc/lib.nix`,
  `config/sysctl.nix`), with `_module.check = true`.
- So NixOS *option surfaces* like `environment.etc`,
  `system.activationScripts`, `boot.kernelParams`, `boot.kernelPackages`,
  `hardware.firmware`, `networking.hostName/timeServers` genuinely work.
- But **`systemd-compat.nix` defines empty stub options** — "TODO, it just
  silently ignores all systemd services": `systemd.services`,
  `systemd.user`, `systemd.tmpfiles` all accept config and render *nothing*.
  A NixOS service module ("services.vaultwarden") evaluates and does
  nothing at runtime.
- No `users.users` module at all: `/etc/passwd` (root/sshd/toxvpn/nixbld)
  is literal text in `base.nix`. Services that would run are hand-scripted
  runit stages in `runit.nix` (currently: sshd baked in with fixed
  config, ntpdate, hostname, static-IP helper).
- Cross-compilation to ARM (arm32-cross-fixes.nix) and not-os-specific
  knobs: `not-os.nix = true` gives **nix-daemon + writable store**
  (trusted-users root, sandbox true), `not-os.sd` boots SD/vfat+ext4 instead
  of squashfs, `not-os.simpleStaticIp` for QEMU.

## Update story vs the self-update invariant

- **No in-place update mechanism.** Outputs are images (squashfs, ext4/
  qcow2 for cloud, iPXE scripts) built on an external machine; the booting
  kernel gets `systemConfig=` as a kernel command-line parameter, the
  initrd and squashfs are fixed at build time — switching a running system
  means booting a new image.
- `ipxe.nix` provides network boot configs that **verify a cryptographic
  signature over all images** ("to ensure only authorized files can run on
  the given hardware") — attractive, but every boot pulls from an external
  image server, which is external machinery by definition.
- With `not-os.nix = true` the box runs Nix and a writable `/nix` store, so
  closure-pushing by hand (nix-copy-closure-style) is conceivable — but
  there is no switch-to-configuration/activate equivalent to make it take
  effect, and no generations. `linux-build-slave.nix` shows a not-os box
  used as a remote Nix builder — the one upstream-acknowledged server role,
  and the one thing in pricklepants' workload list it could serve.
- Invariant **FAILS**: device cannot update itself from the repo without
  external build machinery + re-image, and rollbacks don't exist.

## Fit verdict for pricklepants

**Not suitable as-is** — and not for smallness reasons:

1. Workload services cannot be consumed: `systemd.services` stub-silenced;
   modules that depend on `users.users`, tmpfiles, sops-nix activation
   would silently or explicitly break. All seven workloads become
   hand-written runit stages.
2. No rollback, no generations, no switch tooling — weaker update story
   than current dieted NixOS.
3. Bare in documentation/community: single author, 129 commits, "small
   experimental OS" disclaimer.
4. The genuinely interesting overlap for this fleet: x86_64 + qcow2 images,
   on-device Nix as a remote builder, and the signed-iPXE boot pattern all
   exist — but the runtime service contract pricklepants needs (sops-nix
   secrets, nebula/yggdrasil/wireguard, luanti, vaultwarden) would have to
   be built and maintained by hand, i.e. you inherit a half-written OS.

Cheapest honest conclusion: the 47–48 MB squashfs number proves the
*potential* floor of a Nix-evaluated box; reaching it means forking not-os
and writing the missing service layer — and a fork you alone maintain is
itself external machinery, in the exact sense the invariant rules out.
