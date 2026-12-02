# Liminix on the GL.iNet GL-MT300N-V2

Repo: <https://github.com/telent/liminix> — cloned 2026-12-02, HEAD
`e30be0f0a397b94ca7a6da206cfbac6fc5e8b3c2` (2026-11-12, "gl-mt300a: upgrade
kernel to 6.12.113 (openwrt 25.11)"). All file references below are paths inside
that clone and are authoritative over Liminix prose docs.

## Device definition — `devices/gl-mt300n-v2/default.nix`

- Cross system `mipsel-unknown-linux-musl`, gcc `abi = "32"`, `arch = "mips32"`.
- Imports `modules/arch/mipsel.nix`, `modules/outputs/tftpboot.nix`,
  `modules/outputs/mtdimage.nix`, `modules/outputs/jffs2.nix`.
- `hardware.defaultOutput = "mtdimage"`; load/entry `0x80000000`.
- Flash: `address = 0xbc050000`, `size = 0xfb0000` (15.7 MiB),
  `eraseBlockSize = 65536`; `hardware.rootDevice = "/dev/mtdblock5"`.
- DTS taken from OpenWrt: `${openwrt.src}/target/linux/ramips/dts/mt7628an_glinet_gl-mt300n-v2.dts`.
- `openwrt` is taken from `pkgs` without overriding it, i.e. the **default**
  `pkgs/openwrt` (v23.05.2, kernel 5.15.137) — contrast `devices/gl-mt300a`,
  which sets `openwrt = pkgs.openwrt_25_12` (kernel 6.12.113,
  `pkgs/openwrt/2512.nix`). So this device is still on 5.15.
- WiFi: `mac80211 = pkgs.kmodloader.override { targets = [ "mt7603e" ]; }`,
  firmware fetched from `openwrt/mt76` commit `f24b56f9` as `mt7628_e2.bin`,
  installed to `/lib/firmware`; `wlan = link.build { ifname = "wlan0"; }`.
- Networking: `swconfig` oneshot maps VLAN 1 → ports `1 2 3 4 6t`,
  VLAN 2 → `0 6t`; `eth0.1` = lan, `eth0.2` = wan.
- Kernel config includes `SOC_MT7620 = "y"`, `MTD`, `SPI_MT7621`,
  `NET_RALINK_SOC`, `SWCONFIG`, `MT7603E = "m"` (conditional on WLAN),
  `RALINK_WDT`/`MT7621_WDT` only if a watchdog service is configured.
- `boot.tftp.loadAddress = 0x1400000` with `appendDTB = true` (comment: 10 MB
  was too small, 20 MB works).

## Wireless: AP only

- `modules/hostapd/default.nix` declares one service, `system.service.hostapd`,
  parameterised by `interface` + `params` (hostapd config attrset).
- Profiles: `modules/profiles/wap.nix` and `modules/profiles/gateway.nix`
  contain hostapd `wpa = 2` / `wpa_key_mgmt = "WPA-PSK"` blocks.
- **No `wpa_supplicant` anywhere in the tree** (`grep -rn wpa_supplicant` →
  nothing), and no station/client service. The only "wireless client" support
  in-tree is the Huawei E3372 wwan modem path. Consequence: Liminix can be an
  AP, not a WiFi *client* (STA), out of the box.
- `modules/wlan.nix` only supplies regulatory.db, `insmod`/`rmmod`, and the
  cfg80211/mac80211 crypto/Kconfig scaffolding.

## WireGuard

- No mention of `wireguard` in any `.nix`/`.adoc` file (grep over the tree).
  No service definition, no example, no kernel `WIREGUARD` symbol in any device
  or module config. Kernel symbol would have to be added to the device's
  `kernel.config`, and a service authored around `wg`/`ip`.

## USB storage

- `modules/usb.nix`: `USB`, `USB_EHCI_HCD(_PLATFORM)`, `USB_OHCI_HCD(_PLATFORM)`,
  `USB_STORAGE = "y"`, `USB_UAS`, `SCSI = "y"`, `BLK_DEV_SD`, `MSDOS_PARTITION`,
  `EFI_PARTITION`, `EXT4_FS = "y"`, `FS_ENCRYPTION = "y"`.
- No module for RNDIS/cdc_ether (USB tethering from a phone) and no
  `usb_modeswitch`; only the E3372 NCM path exists.
- There is **no extroot feature**. The nearest in-tree pattern is
  `examples/recovery.nix`: `rootfsType = "ext4"`, `kernel.config.BTRFS_FS = "y"`,
  `hardware.rootDevice = lib.mkForce "/dev/sda1"` with the comment "sda is most
  likely correct for the boot-from-USB case".

## Flash layout / images

- `rootfsType` (`modules/base.nix`) is an enum: `btrfs`, `ext4`, `jffs2`,
  `squashfs` (default), `ubifs`.
- `modules/outputs/mtdimage.nix` builds `firmware.bin` combining kernel, FDT and
  rootfs, plus `flash.scr` (U-Boot TFTP + flashcp commands). Device doc says the
  image can be flashed from the vendor web UI or U-Boot emergency mode because
  stock GL.iNet firmware is an OpenWrt fork.
- `modules/outputs/jffs2.nix` builds the rootfs with
  `mkfs.jffs2 --pad -e <eraseBlockSize> --squash`, i.e. sized to fill the
  partition; squashfs is the alternative.
- Device doc: "Flashing over an existing Liminix system is not possible while
  that system is running… Configure the system with `levitate` if you need to
  make it upgradable."

## Update path — `doc/admin.adoc`

- Writable rootfs (jffs2/btrfs/ext4) → build `outputs.updater`, run
  `./result/bin/update.sh root@device` (min-copy-closure + optional reboot).
- Flags: `--no-reboot`, `--fast` (restart only changed services).
- `min-collect-garbage` deletes packages not in the current closure; **Liminix
  has no generations/environments** — "no way back … except for building the
  previous configuration again".
- Caveat: needs free space for new *and* old packages; **cannot upgrade the
  kernel** when the kernel lives on a raw MTD partition (this device), unless
  booting `extlinux`/FIT from the filesystem.
- `levitate` (`doc/admin.adoc` §Levitate): boots a ramdisk maintenance system so
  the main partitions can be reflashed; must be configured in the *initial*
  image (`levitate.override { config = { services = …; defaultProfile.packages = [ mtdutils ]; }; }`).

## Build / CI

- No `flake.nix` in the repo (non-flake `default.nix` + `-I liminix-config=`).
- `ci.nix` lists `gl-mt300n-v2` among the built devices; builds are published as
  Hydra jobs at <https://build.liminix.org/job/liminix/build/gl-mt300n-v2>
  (no documented binary cache endpoint found).
- Kernel is built from `pkgs/openwrt`'s OpenWrt source + patches
  (`applyPatches.ramips`) plus a kernel.org tarball, all cross-compiled — a
  from-scratch build includes a full MIPS toolchain and kernel.

## Open questions

- Image size for this device was not measured: no size is published on the CI
  job page and a local build was out of scope. The partition is 0xfb0000
  (15.7 MiB) including kernel.
- `mtdblock5` presumably comes from `MTD_SPLIT_UIMAGE_FW` splitting the
  `firmware` partition into kernel/rootfs (the DTS itself declares only
  u-boot, u-boot-env, factory, firmware) — inference from
  `mtdimage.nix`'s `MTD_SPLIT_UIMAGE_FW = "y"`, not stated in prose.
