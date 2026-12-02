# 09 — Flake-built OpenWrt PoC image

Type: prototype
Status: open
Blocked by:

## Question

Produce the first flashable image from this repo.

- Build OpenWrt 25.12 for `ramips/mt76x8` with travelmate, a `wpad` variant,
  `wireguard-tools` + `kmod-wireguard`, `curl`/`ca-bundle`, `cryptsetup`/LUKS
  support, and the read-only + `tmpfs` overlay configuration.
- Wire it into the flake as a package/output (e.g. `packages.<system>.mango-image`)
  with a pinned OpenWrt release; do not hand-edit `flake.nix` (regenerate with
  `nix run .#write-flake`).
- Bake UCI config via `uci-defaults`: AP + STA skeleton, firewall zones,
  tmpfs overlay, no persistent logging.
- Document the build command and flash instructions.

Deliver the artifact path, the flash steps, and any package that had to be
dropped for size.
