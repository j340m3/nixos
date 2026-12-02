current (researched 2026-10-17)

# Reticulum Network Stack (RNS) and the NixOS `services.rnsd` module

Sources: nixpkgs at the repo lock (`ac6b2166e7a9375683b8e98f860f273222337b16`) +
`nixos-unstable` options.json; python package sources
`pkgs/development/python-modules/rns`; upstream `markqvist/Reticulum` and `markqvist/LXMF`.

## Versions / provenance

- PyPI `rns`: **1.5.7** is current (2026); nixpkgs at the repo lock ships **1.5.0**
  (`pkgs/development/python-modules/rns/default.nix`), nixos-unstable HEAD already 1.5.7.
- The project canonical repo is **`markqvist/Reticulum`** (pushed 2026-09-30); a Rust
  rewrite exists (`BeechatNetworkSystemsLtd/Reticulum-rs`) but is not in play here.
- nixpkgs has a dedicated daemon module **`services.rnsd`** since 2026-07-24
  (commit `be36232d8`, `nixos/modules/services/networking/rnsd.nix`), i.e. it already
  existed in the repo's locked nixpkgs snapshot (≈ 2026-08-25 → verified at that rev).
  The fleet's `modules/reticulum.nix` does not use it (hand-rolled units, see the
  concept page).

## What `services.rnsd` offers (module at the lock)

- Options: `enable`, `package` (default `pkgs.rns`), `packageBinaryName`, `settings`
  (`pkgs.formats.configobj` tree — the exact Reticulum configfile format; `rnsd --exampleconfig`
  to see one), `identityFile` plus named `identities` files copied into
  `$STATE_DIRECTORY/storage/…`, `extraGroups` (e.g. `dialout` for serial RNodes),
  `healthCheck.enable/intervalSeconds/timeoutSeconds` (waits until `rnstatus` succeeds),
  `openMulticastPorts`, `enableUdevRules` (symlinks Heltec T5/S3 + RAK4631 dongles to
  `/dev/rnode%N`).
- Unit: `rnsd.service` with `DynamicUser`, `StateDirectory = "rnsd"`, `--config $STATE_DIRECTORY`.
- Multicast rule (when enabled): `ip46tables -m pkttype --pkt-type multicast -m multiport
  --dports 27916,42671 -j nixos-fw-accept` (iptables branch; nftables branch in
  `extraInputRules`).

> CONTRADICTION: the upstream module's multicast dport list (`27916, 42671`) disagrees with
> RNS source: `RNS/Interfaces/AutoInterface.py` defines `DEFAULT_DISCOVERY_PORT = 29716`
> and `DEFAULT_DATA_PORT = 42671`, unchanged across tags **0.8.1 → 1.5.5/master**
> (checked). `29716` is what the fleet's hand-rolled rule opens (`modules/reticulum.nix:43-46`)
> — the repo module is right and the nixpkgs module would miss discovery traffic. Worth
> filing upstream; for this fleet no action needed (rule hand-rolled anyway).

- LXMF counterpart: **no `services.lxmf`** module exists in nixpkgs (options.json: none);
  `pkgs.rns` intentionally bundles `lxmf` via a small wrapper package
  (`pkgs/by-name/rn/rns/package.nix` — `pythonPackages.rns` + lxmf with
  `propagateRns = false`).

## CLI semantics exercised by the fleet module

- `rnsd --service --verbose`: `-s/--service` = "rnsd is running as a service and should log
  to file" (`RNS/Utilities/rnsd.py`); equivalent `-s` exists on `lxmd`
  (`LXMF/Utilities/lxmd.py`). Without `--config`, both read `/root/.reticulum` or
  `/root/.lxmf` (script runs as root — see concept page).
- AutoInterface works on any UDP-capable underlay, so it pairs fine with the nebula
  overlay and Tailscale-style meshes as transport-agnostic links.
