---
title: liminix — Nix-based OpenWrt-style embedded OS
url: https://www.liminix.org/doc/
kind: primary
accessed: 2026-10-19
---

# liminix — telent / Daniel Barlow, Nix-based embedded router OS

## What it is

- "A Nix-based collection of software tailored for domestic wifi router or IoT
  devices, of the kind that OpenWrt or DD-WRT or Gargoyle or Tomato run on."
  Explicitly "**It's not NixOS on your router**: we target devices that are
  underpowered for the full NixOS experience." It uses **busybox** tools,
  **musl** instead of GNU libc, and **s6-rc** instead of systemd. A
  reboot/rewrite of the author's earlier **NixWRT**.
- Author: **Daniel Barlow** (dan@telent.net), sole project leader; funded by
  NLnet / NGI0 Entrust (period 2022-12 → 2026-01). Canonical repo
  `gti.telent.net/dan/liminix`, read-only mirror `github.com/telent/liminix`
  (189 stars, 1.7k+ commits); IRC #liminix on OFTC; three low-volume mailing
  lists; rendered manual republished per main-branch commit.
- Base: Linux kernel built per-device (OpenWrt-lineage sources; wifi drivers
  built from the same kernel source since 2024-02), musl userland, s6/s6-rc
  supervision, no systemd at all, no glibc.
- Target hardware = OpenWrt-class devices only: Belkin RT-3200/Linksys E8450,
  GL.iNet GL-AR750/GL-MT300A/GL-MT300N-v2, OpenWrt One, TP-Link Archer AX23,
  Turris Omnia, Zyxel NWA50AX, QEMU (MIPS big-endian, aarch64, armv7l). The
  `devices/` tree contains **no x86_64 target**.

## Maturity / activity as of 2026

- First tagged release **v1.0.0 (April 2025)** — author: "works for me and I
  would say it has seen lots of use in the particular applications of 'home
  wifi router' and 'wireless extender'". Not "finished"; semver-adjacent
  bump policy (minor = new features, major = breaks out-of-tree
  configs/modules); `NEWS` file is the breaking-changes ledger.
- Development on main, built against **nixpkgs unstable**; users should pick a
  CI-green revision (ci.nix/ci-all.nix ship with the repo).
- Alive: mirror pushed 2026-10-03; blog posts through 2026-09-13 ("Secret
  dogfood") and 2026-05-16. Single-maintainer project.

## Footprint

- **No absolute published image/closure size.** Size is dictated by the
  target flash: supported devices carry 16 MB NOR flash + 128 MB RAM
  (GL-AR750) up to 128 MB NAND + 512 MB RAM (Zyxel NWA50AX, whose firmware
  partition is 40 MB: 8 MB kernel + 32 MB UBI rootfs) and 256 MB NAND +
  1 GiB RAM (OpenWrt One). The whole point is fitting OpenWrt-class flash,
  so closures land in the tens of MB — roughly an order of magnitude below
  the ~2.4 GiB dieted-NixOS host, before the workload costs.
- Debugging tool for size blowups: `outputs.manifest` (JSON of the whole
  filesystem) → `nix-store --query` per path.

## Module reuse — ordinary NixOS modules? No

- Uses the **NixOS module infrastructure code** (syntax, type system, merge
  rules) but **not** the NixOS option modules themselves: "We don't use the
  NixOS modules themselves, because the underlying system is not similar
  enough for them to work."
- Model differs structurally: importing a module only registers a *service
  template* under `config.system.service.<name>`; a service must be
  instantiated by calling `<template>.build {...}` and assigning it in
  `config.services.<name>`. Deliberate design so one template can yield
  multiple instances (two sshd on different ports, etc.). NixOS-style
  "unlock one option and get the unit" does not exist.
- Shipped templates cover router needs: hostapd, bridge, dhcpc/dhcp6,
  dnsmasq, firewall (nftables), ntp, ppp/pppoe/l2tp, ssh, vlan, uevent-rule /
  round-robin / health-check controllers. **Nothing like**
  `services.vaultwarden`, `services.luanti`, `services.wireguard`,
  nebula, or yggdrasil exists — each workload would be a hand-written
  `pkgs.liminix.services.longrun { name; run = "..."; }` plus a musl
  cross-build of the package.
- Secrets ≠ sops-nix: literal secrets in `configuration.nix` end up
  world-readable in the `/nix/store` baked into the image. Runtime alternative
  is a "secrets service" fetching an HTTPS JSON blob (basic auth) or reading a
  Tang/Clevis-encrypted file, supported only for params of type
  `liminix.lib.types.replacable` (ppp user/password, ssh authorizedKeys,
  hostapd params). No age-key/credit-derived identity flow.

## Update story vs the self-update invariant

- Initial install = one monolithic `firmware.bin` flashed via vendor web UI
  ("debrick"), OpenWrt `mtd`, or TFTP + U-Boot over serial.
- In-place updates exist **only on a writable rootfs** (jffs2/btrfs — anything
  but squashfs) and are **push-based from a build machine**: build
  `outputs.updater`, run `result/bin/update.sh root@device` — it copies
  changed closures over SSH with `min-copy-closure`, optionally
  `--fast` (restart only services whose store paths changed) or
  `--no-reboot`, then reboots.
- No generations: "Liminix does not have the NixOS concept of environments or
  generations, and there is no way back from this except for building the
  previous configuration again" — except: `update.sh` leaves timestamped
  `/mnt/*configuration` symlinks that a rescue system can re-activate (and
  rescue boot is on you, e.g. `examples/recovery.nix`).
- Kernel upgrade only works if the bootloader reads the kernel from the
  filesystem (extlinux/FIT); raw MTD/UBI kernel partitions must be reflashed —
  the safety path for that is **levitate** (configures, at initial install, a
  maintenance ramdisk; soft-reboot into it, copy `firmware.bin` over scp,
  `flashcp` it).
- The device **never evaluates anything**: no Nix daemon, no eval on device
  ("Target devices… are unlikely to have the CPU power and disk space to be
  able to build it in situ, so the build process is based around
  'cross-compilation' from another computer"). A deployed box therefore
  cannot update itself from a git repo — an external machine must eval,
  build, and push. **Invariant FAILS by design.**

## Fit verdict for pricklepants

**Not suitable.** In order of weight:

1. **No x86_64 device target exists** — an Ionos x86_64 VPS cannot run
   liminix images at all (the QEMU devices are MIPS/aarch64/armv7 dev
   targets).
2. **Self-update invariant fails by design** (push-from-build-host,
   no on-device eval, no generations).
3. **Zero package-module reuse** for the workload list — all seven services
   are DIY s6-rc templates + musl cross-builds; sops-nix is not consumable
   (different secret mechanism entirely).
4. Remote-builder role is inverted: liminix devices are consumers of builds,
   not builders (no nix, no binfmt).

Good OS for its declared purpose (small routers/APs), where its musl/busybox
closure is the feature — not a NixOS stand-in for a VPS workload cluster.
