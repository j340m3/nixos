# Liminix on the MT7628 (GL-MT300N-V2 "Mango")

What it takes to run this repo's router on Liminix, derived from the device
definition, not from Liminix prose: see
[liminix-glm300n-v2](../sources/liminix-glm300n-v2.md).

## What already works

- **Kernel/SoC**: MT7628 supported via `SOC_MT7620`, Ralink Ethernet, SPI-NOR,
  MTD, swconfig VLANs for one WAN + one LAN. Kernel is 5.15.137 for this device
  (default `pkgs/openwrt` = OpenWrt 23.05.2), even though the repo has a 25.12 /
  6.12.113 source set already used by `gl-mt300a`.
- **WiFi AP**: `mt7603e` module + `mt7628_e2.bin` firmware (from `openwrt/mt76`)
  and a hostapd service. This is the same driver/firmware stack OpenWrt uses.
- **USB storage**: `USB_STORAGE`, `SCSI`, `BLK_DEV_SD`, `EXT4_FS` are built in.
- **Flash**: 15.7 MiB `firmware` partition, 64 KiB erase blocks, root on
  `/dev/mtdblock5`; `squashfs` (default) or `jffs2` rootfs; monolithic
  `firmware.bin` flashable from U-Boot or the vendor UI.
- **Updates**: `update.sh` (min-copy-closure) only works on a *writable* rootfs
  and **cannot replace the kernel** on this device, because the kernel lives on
  a raw MTD partition. Monolithic squashfs → reflash only, via `levitate` (must
  be baked into the initial image).

## What is missing (authoring work, not upstream bugs)

| Need | State in Liminix HEAD `e30be0f0` | Work |
|---|---|---|
| WiFi **client** (STA) for hotel uplink | no `wpa_supplicant` anywhere, no client service; only hostapd | write a service around `pkgs.wpa_supplicant` + `nl80211`/`wpa_cli`; needs a control interface and DHCP on the STA link |
| **WireGuard** | no service, no kernel `WIREGUARD` symbol | add `WIREGUARD = "y"` to device kernel config, write a service around `wg` + `ip`, handle DNS/route and the portal-before-tunnel ordering |
| USB tethering (phone) | no RNDIS/cdc_ether, only Huawei E3372 | add `USB_NET_RNDIS_HOST`/`USB_NET_CDCETHER` + a DHCP client on `usb0` |
| Extroot | no feature; nearest pattern is `examples/recovery.nix` (`rootfsType = "ext4"`, `rootDevice = /dev/sda1`) | boot from USB by changing `rootDevice`, or grow the jffs2 rootfs — no overlay pivot like OpenWrt's |
| Generations / rollback | none by design (`doc/admin.adoc`) | keep the previous `firmware.bin`/config; rollback = rebuild |

None of these is a hard blocker in the "impossible" sense; each is a
NixOS-module-sized piece of work in a codebase whose service idiom
(`config.system.callService`, s6-rc) is unlike NixOS systemd units.

## Flake integration (this repo)

Liminix has **no `flake.nix`** — it is consumed as
`import (fetchTarball …) { … }` / `-I liminix-config=`, with
`nix-build -A outputs.mtdimage`. To use it from a flake you must either:

- wrap it with `flake-compat` and pin it as an input (`inputs.liminix.url =
  "github:telent/liminix/<rev>"`), then `import inputs.liminix { … }`; or
- use its overlay/`pkgs.liminix` from a `perSystem` package, building the image
  as a flake output (`packages.${system}.mango-image`).

Either way the image derivation is **not** a NixOS module: it takes its own
config attrset (`imports`, `services`, `hardware`, `kernel`), so this repo's
aspects cannot be reused. Cross-compilation is internal (mipsel-unknown-linux-musl);
there is no `nixosConfigurations`-style eval and no `nixos-rebuild`.

## CI / update path

- `ci.nix` builds `gl-mt300n-v2`; results appear at
  <https://build.liminix.org/job/liminix/build/gl-mt300n-v2>. No documented
  binary cache, so first build (toolchain + kernel + musl userland) is hours on
  a normal machine; subsequent builds reuse the store.
- Updates are imperative (`update.sh`, `--fast`, `min-collect-garbage`) against a
  running device, not declarative activation. There is no generation to roll
  back to.
- Last upstream commit moved `gl-mt300a` to 25.12/6.12.113; `gl-mt300n-v2` still
  pins 23.05.2/5.15.137, so a kernel bump is a local patch (change
  `openwrt = pkgs.openwrt_25_12;` and the DTS path) that has not been tested by
  upstream CI.

## Verdict

Liminix gives you a small, auditable, Nix-built image with a working AP and USB
storage on this exact board, but **no travel-router functionality**: no STA, no
WireGuard, no portal login, no extroot, no generations and no kernel updates
without reflashing. Getting to parity with a stock OpenWrt + travelmate setup is
several hundred lines of service code plus per-boot operational discipline, and
it must be re-verified on every nixpkgs bump. See
[mango-travel-router](../syntheses/mango-travel-router.md).
