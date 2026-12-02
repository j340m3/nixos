# Mango PoC image: OpenWrt 25.12 from the flake (ticket 09)

The first flashable image for the travel-router PoC. Built by
`packages.x86_64-linux.mango-image` in
[`modules/mango/image.nix`](../../../modules/mango/image.nix); device and
runtime background in the
[Mango travel-router synthesis](mango-travel-router.md).

## Bottom line

`nix build .#mango-image` produces a 7.63 MiB OpenWrt 25.12.6 sysupgrade image
for `ramips/mt76x8` / `glinet_gl-mt300n-v2`. It boots read-only squashfs with a
forced tmpfs overlay, has travelmate, WireGuard, cryptsetup plus the dm-crypt
kernel modules, USB storage and mwan3, and writes neither configuration nor logs
to NOR. LuCI is omitted to fit the flash and RAM budget. The AP is deliberately
open and is labelled a PoC; ticket 16 replaces it with a vault-derived key.

## Artifact

| field | value |
|---|---|
| flake output | `.#mango-image` (`x86_64-linux`) |
| artifact | `$(nix build --print-out-paths .#mango-image)/mango-sysupgrade.bin` |
| image size | 7,995,686 B (7.63 MiB), padded to `0x7a0000` |
| firmware partition | 16,064 KiB (16,449,536 B); ~8.4 MiB headroom |
| image sha256 | `28bd7d2c9e66a82ed2aca18b242233a228de515458e7c1b81515d707a51a3c23` |
| NAR sha256 (SRI) | `sha256-iqH4ONRuH+e3r7h0DLFWD6oNZQ91KJBn4AwoYqlarHg=` |
| rootfs | squashfs, 5.60 MiB compressed / 16.4 MiB uncompressed |
| kernel | 6.12.112 uImage, 2,123,827 B; squashfs superblock at offset 2,123,891 |
| manifest | `mango.manifest` beside the image, 5,306 B |
| extras | `sha256sums` (generated for the sysupgrade image, 87 B) |

Only the sysupgrade image is shipped. There is no factory image; OpenWrt's
device page lists the sysupgrade image as the install image too.

## What is in it

Base: OpenWrt 25.12.6, target `ramips/mt76x8`, profile
`glinet_gl-mt300n-v2`, 128 MB RAM / 16 MB NOR. ImageBuilder release tarball
`sha256-7f26c50440cadd83362c444778f80f4a214ee76f3c192ef85ef074f2c56d89ec`
(`sha256-fybFBEDK3YM2LERHePgPSiFO5288GS74XvB08sVtiew=`) pinned in
`fetchurl`.

| package | why |
|---|---|
| `travelmate` 2.4.9-r7 | STA uplink manager, portal heartbeat, per-uplink `.login` hooks |
| `wpad-basic-mbedtls` | hostapd/wpa_supplicant for AP+STA; the full `wpad-mbedtls` was dropped for size |
| `wireguard-tools` 1.0.20260223-r1 + `kmod-wireguard` | tunnel tooling and kernel module |
| `curl` + `ca-bundle` | Tang unlock, portal scripts, TLS validation |
| `cryptsetup` 2.8.0-r1 + `kmod-dm` | LUKS userspace and device-mapper; `kmod-dm` pulls `dm-crypt.ko` |
| `kmod-crypto-xts`, `kmod-crypto-essiv`, `kmod-crypto-cbc`, `kmod-crypto-sha256` | XTS/ESSIV/cbc/sha256 for the LUKS2 vault |
| `kmod-usb-storage`, `kmod-usb-storage-uas`, `kmod-fs-ext4` | USB card reader and ext4 for the vault |
| `mwan3` 2.12.0-r3 | failover policy; installed but not configured yet |

Verified in the built rootfs: `dm-crypt.ko`, `dm-mod.ko`, `xts.ko`, `essiv.ko`,
`cbc.ko`, plus the listed userspace tools. The generic kernel config has
`# CONFIG_BLK_DEV_DM is not set` and `# CONFIG_CRYPTO_XTS is not set`, but the
target's kmod packages carry the modules; do not trust the generic config on
this point.

### Dropped for size or scope

- **LuCI** — the largest omission. The PoC is managed over SSH and UCI. If a web
  UI is ever needed, expect several MiB and a re-measured budget.
- **`wpad-mbedtls`** — replaced by `wpad-basic-mbedtls`; enough for WPA2/AP+STA,
  not the full enterprise feature set.
- **extroot / `block-mount` / ext4 tooling** — the USB port is reserved for the
  LUKS vault in the PoC. Root persists nowhere by design.
- **USB tethering, LTE, IPv6 tunnel helpers** — not in ticket 09's scope.
- **`kmod-crypto-aes` does not exist** as a package name; the cbc/xts modules
  are the correct dependency. `kmod-dm` also has no separate `kmod-dm-crypt`.

## Runtime layout

### Read-only root with a tmpfs overlay

The stock preinit script calls `mount_root start`, which finds/creates
`rootfs_data` in the free NOR space, formats it as jffs2 on first boot and makes
the overlay persistent. Ticket 02 forbids that. Two overrides in
`modules/mango/files` change the behaviour:

- `lib/preinit/80_mount_root` calls `mount_root ram` and hooks
  `preinit_mount_root`; the tmpfs upper layer becomes `/overlay` and the
  squashfs lower layer stays read-only.
- `etc/init.d/done` is replaced with a no-op (`START=99`, empty `start()`).
  The stock script's `mount_root done` would otherwise run `jffs2_switch` and
  format `rootfs_data` later in boot.

Result: `/etc` is writable in RAM, but every change disappears on reboot. Any
configuration that must survive has to be baked into the image (UCI files or
`uci-defaults`) or re-applied after boot. Nothing logs to NOR: `system` sets
`log_size 0` / `log_file ''`, so `logd` keeps a 64 KiB RAM buffer only.

### Baked config

| file | content |
|---|---|
| `etc/config/network` | LAN bridge `br-lan` = `eth0.1`, static 192.168.8.1/24; WAN = `eth0.2` DHCP; `wan6` DHCPv6; `wwan` DHCP for the STA |
| `etc/config/wireless` | `radio0` on `platform/10300000.wmac`, 2.4 GHz, channel 6, HT20; AP `mango-poc`, **open**, on `lan`; disabled STA `sta0` on `wwan` |
| `etc/config/firewall` | LAN/WAN zones, `wwan` in WAN, masq + MTU fix, LAN→WAN forwarding, DHCP renew and ping allowed |
| `etc/config/dhcp` | dnsmasq on LAN, leases in `/tmp`, WAN/WWAN ignored |
| `etc/config/system` | hostname `mango`, UTC, `log_size 0`, empty `log_file` |
| `etc/uci-defaults/99-mango` | explicit no-op first-boot hook; later revisions derive the AP key here |
| `etc/motd` | AP/LAN/overlay/log caveats on login |

`mwan3` is enabled by its package but has no members, policies or rules yet;
ticket 16 owns routing and the kill switch. The open AP is a bench-only
shortcut: anyone in range gets LAN access, and there is no WPA2 key to leak
because there is no key. Do not use this image outside the bench.

## Build

```sh
nix build .#mango-image
# artifact:
ls -l result/mango-sysupgrade.bin
sha256sum result/mango-sysupgrade.bin
```

The derivation is a **fixed-output derivation**. ImageBuilder downloads target
packages from `downloads.openwrt.org` during the build, so Nix cannot sandbox
the network in the usual way; `outputHash` pins the NAR hash of the output
directory instead. Any change to the package list, files, or upstream package
resolution changes the image and fails the build with a hash mismatch. Update
the hash only after inspecting the new artifact.

Reproducibility: the build pins `SOURCE_DATE_EPOCH` to `1792273538` (the
25.12.6 target archive date) and rewrites `include/toplevel.mk` so the
ImageBuilder cannot derive the epoch from a script mtime that `postPatch` has
just changed. `nix build --rebuild --no-link .#mango-image` succeeds, so a
fresh build reproduces the NAR hash above.

One upstream trap: OpenWrt's `sha256sums` also hashes the BOM file, whose
`bom.cdx.json` embeds a build timestamp. Copying that file into `$out` made the
fixed-output NAR hash differ on every build even though the sysupgrade image
was byte-identical. The package now writes its own one-line `sha256sums` for
`mango-sysupgrade.bin`, which keeps the output deterministic.

### Sandbox fixes in the derivation

ImageBuilder assumes a normal Linux host. The derivation's `postPatch` makes it
work in the Nix sandbox:

- grants the exec bit to every file with a shebang, then runs `patchShebangs .`
  (helpers under `scripts/` are invoked by path and lack the bit);
- rewrites `rules.mk`'s hard-coded `SHELL:=/usr/bin/env bash` to the Nix bash,
  and replaces the `TRUE`/`FALSE` helpers that also call `/usr/bin/env`;
- removes the bundled `staging_dir/host/bin/wget` symlink to `/usr/bin/wget`;
- adds `--no-chown` to the ImageBuilder's `apk add` call. The Nix builder cannot
  chown, and `apk` otherwise aborts with one error per installed file. Image
  ownership is still root: mksquashfs runs under fakeroot with
  `unknown-is-root`, which is confirmed by the build's `unknown (0)` uid/gid
  report.

## Flash

### First install (vendor firmware or U-Boot)

U-Boot web recovery is the reliable path and does not depend on LuCI:

1. Power off. Connect the computer to the **LAN** port, nothing on WAN.
2. Set the computer to `192.168.1.2/24`.
3. Hold reset, power on, keep holding until the LED flashes five times, then
   release.
4. Browse to <http://192.168.1.1>, choose `mango-sysupgrade.bin`, update, and
   wait (minutes; do not power off).
5. The device comes up at `192.168.8.1` with the open AP `mango-poc`.

Some vendor firmware versions also accept the sysupgrade image through their
own "flash firmware" page; U-Boot recovery is the fallback and the documented
recovery route. The U-Boot TFTP recovery expects a server at `192.168.1.2` and
the image renamed to `openwrt-gl-mt300an.bin`.

### Upgrade from existing OpenWrt

```sh
scp result/mango-sysupgrade.bin root@192.168.8.1:/tmp/
ssh root@192.168.8.1 'sysupgrade -n /tmp/mango-sysupgrade.bin'
```

Use `-n`: the tmpfs overlay means there is no meaningful saved config, and a
fresh image is the intended state. The root password is empty after a fresh
flash; set one before exposing the device.

### Recovery

Repeat the U-Boot web-recovery steps. The vendor firmware and the stock
OpenWrt sysupgrade image both flash the same way; keep a copy of the vendor
image for a full rollback.

## Verification performed

- `nix build .#mango-image` succeeds and the fixed-output hash matches the
  produced output.
- Manifest contains every requested package with the versions above.
- Squashfs rootfs contains `dm-crypt.ko`, `dm-mod.ko`, `xts.ko`, `essiv.ko`,
  `cbc.ko`.
- Custom files are present with the intended modes: UCI configs read-only
  (`-r--r--r--`), `uci-defaults`, preinit and `done` executable.
- mksquashfs reports one uid and one gid, both `unknown (0)`; the image is
  root-owned despite the unprivileged build.
- Image fits the 16,064 KiB firmware partition with ~8.4 MiB headroom.

Not yet done: the image has not been flashed to hardware, no portal or Tang
unlock has run on-device, and no throughput or power-loss test exists. Those are
ticket 10 and later.
