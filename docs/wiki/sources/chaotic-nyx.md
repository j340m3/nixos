---
title: Chaotic-Nyx docs (nyx.chaotic.cx) — usage, modules, cache
url: https://www.nyx.chaotic.cx/
kind: primary
accessed: 2026-10-17
---

# Chaotic-Nyx (chaotic-cx/nyx) — official usage docs

What it is: a Chaotic-repo-style **pre-built package overlay + binary cache**
for bleeding-edge packages (`_git` variants, e.g. `firefox-nightly`,
`lan-mouse_git`, `linuxPackages_cachyos` kernels, `mesa_git`) built on top of
nixpkgs, served from `nyx-cache.chaotic.cx` for x86_64-linux,
aarch64-linux, aarch64-darwin.

- Input: `chaotic.url = "github:chaotic-cx/nyx/nyxpkgs-unstable"`
  (as in `flake.nix:14`).
- **On nixos-unstable** (this repo's track): import
  `chaotic.nixosModules.default` — it adds the binary cache
  (`nix.settings` substituters/keys) **automatically**, plus the overlay
  and the `nix.registry` entry. Toggleable via
  `chaotic.nyx.cache.enable`, `chaotic.nyx.overlay.enable`,
  `chaotic.nyx.registry.enable`.
- On stable channels: import the three split modules
  (`nyx-cache`, `nyx-overlay`, `nyx-registry`).
- **Cache-friendliness rule**: do NOT set `inputs.nixpkgs.follows` on the
  `chaotic` input — the docs' kernel-rebuild troubleshooting explicitly says
  "if `nix eval chaotic#...` differs from
  `github:chaotic-cx/nyx/nyxpkgs-unstable#...`, you're probably adding an
  `inputs.nixpkgs.follows` to `chaotic`; simply remove it". This repo
  correctly leaves chaotic without `follows` (`flake.nix:14`, no following
  line) while *every other* input follows `nixpkgs` (`flake.nix:17-77`).
- Options table: `chaotic.mesa-git.enable`, `chaotic.hdr.enable`,
  `chaotic.duckdns.*`, `chaotic.nyx.overlay.onTopOf`
  (`"flake-nixpkgs"` vs `"user-pkgs"` — user-pkgs defeats the cache),
  `chaotic.zfs-impermanence-on-shutdown.*`.
- Repo-specific warning that motivated ADR-0000's 2026-10-16 amendment:
  depending on `linuxPackages_cachyos` = a hard dependency on this cache
  (see `docs/adr/0000-update-independence-with-opportunistic-cooperation.md`).
