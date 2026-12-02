# 09 — Flake-built OpenWrt PoC image

Type: prototype
Status: resolved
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

## Answer

Built 2026-12-02. The image is a flake package, not a hand-copied artifact:

```sh
nix build .#mango-image
# => result/mango-sysupgrade.bin
```

Current store output:
`/nix/store/rh9yl05bcd8lgr0k32dlniy22dwnndwk-mango-image-25.12.6/mango-sysupgrade.bin`
(7,995,686 B; sha256
`28bd7d2c9e66a82ed2aca18b242233a228de515458e7c1b81515d707a51a3c23`). The
derivation is fixed-output, so the NAR hash
`sha256-iqH4ONRuH+e3r7h0DLFWD6oNZQ91KJBn4AwoYqlarHg=` fails the build if a
change silently alters the image; `nix build --rebuild` confirms it is
reproducible. The package writes its own `sha256sums` because upstream's file
also hashes the BOM, whose build timestamp varies. `flake.nix` was not edited.

The image is OpenWrt 25.12.6 `ramips/mt76x8`, profile
`glinet_gl-mt300n-v2`, with travelmate 2.4.9-r7, `wpad-basic-mbedtls`,
wireguard-tools + kmod-wireguard, curl/ca-bundle, cryptsetup 2.8.0-r1,
kmod-dm + XTS/ESSIV/cbc/sha256, USB storage/UAS, ext4 and mwan3. The rootfs is
squashfs (5.60 MiB compressed); `lib/preinit/80_mount_root` calls
`mount_root ram` and `etc/init.d/done` is a no-op, so the overlay is tmpfs and
`rootfs_data`/jffs2 is never created. `system` sets `log_size 0` and an empty
`log_file`: logs stay in a RAM buffer.

Baked UCI: LAN bridge 192.168.8.1, WAN `eth0.2` DHCP, `wwan` DHCP for STA,
firewall LAN/WAN zones with `wwan` in WAN and masq/forwarding, dnsmasq leases
in `/tmp`, AP `mango-poc` on radio0. The AP is **open** and PoC-only; ticket 16
replaces it with a vault-derived key. STA is a disabled skeleton (`sta0`) for
travelmate to drive.

Dropped for size/scope: **LuCI** (the big one), full `wpad-mbedtls`
(downgraded to `wpad-basic-mbedtls`), extroot/`block-mount` and USB tethering.
There is no package named `kmod-crypto-aes`; `kmod-dm` carries `dm-crypt.ko`.

Flash steps and the ImageBuilder sandbox fixes are in
[the PoC image synthesis](../../../docs/wiki/syntheses/mango-poc-image.md).
Short version: first install through U-Boot web recovery (PC
`192.168.1.2/24`, LAN port, hold reset through five LED flashes, browse
`192.168.1.1`, upload the sysupgrade image); afterwards
`scp result/mango-sysupgrade.bin root@192.168.8.1:/tmp/` and
`sysupgrade -n /tmp/mango-sysupgrade.bin`. U-Boot TFTP recovery expects the
image renamed to `openwrt-gl-mt300an.bin` and a server at `192.168.1.2`.

Verified in the built rootfs: custom file modes, the full manifest, and
`dm-crypt.ko`/`dm-mod.ko`/`xts.ko`/`essiv.ko`/`cbc.ko`; mksquashfs reports
uid/gid 0. The image is not yet flashed and no on-device test has run — that is
ticket 10. The rest of the question stands; the vendor-flash caveat is that
U-Boot recovery is the reliable first-install path because the image has no
LuCI.
