---
title: sixos — nixpkgs-based OS with s6 instead of systemd
url: https://codeberg.org/amjoseph/sixos
kind: primary
accessed: 2026-10-19
---

# sixos — Adam Joseph (amjoseph), s6-based nixpkgs OS

## What it is

- "A GNU/Linux distribution utilizing the nix package manager and S6 init
  system" — nixpkgs **packages**, skarnet **s6/s6-rc** supervision, replaces
  systemd-dependent programs with non-systemd ones: **mdevd** for
  systemd-udevd, **libudev-zero** for libudev. First public release announced
  at 38C3 (talk 2024-12-27): "a two year project".
- **Authorship verified: Adam Joseph (amjoseph) on Codeberg/Discourse — NOT
  Kranzes.** The discourse thread and the talk page both name Adam Joseph;
  nothing in the project's history links Kranzes to it.
- **Not a fork of NixOS**: the 38C3 abstract states "Sixos is not a fork of
  NixOS. It shares no code with `nixpkgs/nixos`, nor is any part of it derived
  from NixOS. Sixos and NixOS both depend on `nixpkgs/pkgs`." glibc-based
  (nixpkgs userspace), only the udev stack and the init/unit bridge are
  replaced.
- Three layers: **ownerboot** (optional owner-controlled bootloader — mutable
  firmware all the way to the reset vector is built as part of the sixos
  config, closing the unencrypted-ESP/initrd-ssh-key hole), **infuse.nix**
  (deep-override combinator that replaces the NixOS module system), **sixos**
  (an alternative for `nixpkgs/nixos`).
- Provenance: began as "Western Semiconductor's production cluster
  expressions" (author's company; six-demo README). GPLv3-only.
  Runs (per the author) on his workstations, servers, twelve routers, a pile
  of disposable laptops, and his company's **24-server/768-core buildfarm**.

## Maturity / activity as of 2026

- Codeberg `amjoseph/sixos`: **594 commits, master-only, no tags/releases**,
  ~120 stars, single author. Commits through **2026-10-09**
  (`services.firewall: enable reloading`, `mkConfiguration: support
  target/{restart,reload}`) — actively developed, small fanbase.
- Docs are thin: top-level README is a stub of talk/slides/demo links; real
  documentation = the s6-ecosystem `doc/README.md` (+FAQ) carried from the
  demo repo, explaining targets, funnels, readiness and sharp edges of
  s6-rc.

## Footprint

- **No published closure/image figures.** The project's motivation is
  init-freedom / ABI stability ("systemd's failure to provide Linux-grade ABI
  stability creates a large and tempting attack surface"), not smallness.
  Being nixpkgs-glibc-based, expect **NixOS-scale, not Alpine-scale**.
- The practical "footprint" cost is build machinery, not disk: almost no
  hits from `hydra.nixos.org` because nearly everything depends on
  libudev→systemd and sixos must rebuild it without ("be prepared for lots
  of compilation"); The Virus Lounge hosts binaries at `cache.tvl.fyi` for
  throwaway evaluation; production users are told to build their own
  binaries.

## Module reuse — ordinary NixOS modules? No (by design)

- Shares no code with `nixpkgs/nixos`; the module system is replaced by
  **infuse**. Per the talk: a sixos *service* (`svcs/by-name/<svc>/service.nix`)
  is to sixos what an uninstantiated `package.nix` is to nixpkgs; a sixos
  *target* is like an instantiated package; the `targets` set is a scoped
  fixpoint; `override`, `callPackage`, `overrideAttrs` work on targets.
- Services are declared against the s6 vocabulary (`before`/`after` like
  systemd's Requires+After; `wants` partially implemented; the rest of the
  12 systemd dependency types deliberately not — an automatic systemd-unit →
  s6 converter is "extremely impossible").
- Kept from NixOS "wherever possible": atomically-activated immutable
  configurations and `/run` layout. Not kept: `nixos-rebuild`-style tooling,
  the hundreds of `services.*` modules, sops-nix, home-manager integration
  (nothing in the docs binds these).

## Update story vs the self-update invariant

- **No documented deployment/update mechanism.** The demo builds everything
  off-device: `nix run --impure -f six-demo host.demo.configuration.vm`;
  hosts built from a "site" repository (scope of hosts, cfg-like `tags`,
  ownerboot builds the boot chain into the image). Atomic activation is
  kept from NixOS ideas, and recent commits (2026-10) add service
  `restart/reload` targets — but there is no published equivalent of
  `nixos-rebuild switch` for a remote host, and nothing about a device
  pulling/configuring itself from a git repo.
- Invariant **not satisfied** (documented mechanism absent). Not provably
  impossible — the box could run nix from nixpkgs and someone could wire
  closure-push + `six activate` — but that is exactly the external
  machinery the invariant forbids, and no upstream docs describe it.

## Fit verdict for pricklepants

**Not suitable in 2026.**

1. **Single-author rolling project, no releases, thin docs** — the whole
   operating layer (users, secrets, services) is DIY at the target
   granularity.
2. **Zero NixOS module reuse**: all seven workload services
   (vaultwarden, luanti, wireguard, nebula, yggdrasil, sops, the
   remote-builder machine config) become hand-written `svcs/by-name`
   definitions + several are blocked by the systemd-free nixpkgs
   rebuild burden they trigger.
3. sops-nix / age identity flow has no equivalent here.
4. No published footprint gain to offset any of the above — minimality is
   not the project's goal.

The technically interesting parts (ownerboot whole-firmware provisioning,
process supervision, the infuse abstract) don't transfer to the invariant
"self-update from the repo, no external machinery".

## Where each claim comes from

- Codeberg `amjoseph/sixos` README + `doc/` (carried in GNUmer/sixos fork
  rendering; doc/README.md + doc/FAQ.md).
- media.ccc.de `38c3-sixos-a-nix-os-without-systemd` (author, first public
  release, no-fork statement, buildfarm usage, infuse/target design,
  systemd-dependency stance).
- `amjoseph/six-demo` README (Western Semiconductor provenance, near-zero
  binary-cache hits, TVL cache guidance, site/tags/hosts layout).
- Codeberg API commit listing for activity dates (2026-06-26 infuse v2.6;
  2026-10-09 firewall reloading).
