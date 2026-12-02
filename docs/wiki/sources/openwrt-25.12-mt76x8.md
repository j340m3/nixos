# OpenWrt 25.12 on ramips/mt76x8 (GL-MT300N-V2)

Primary evidence read 2026-12-02 from the `openwrt-25.12` branch, release
25.12.6 (kernel 6.12.112 per `profiles.json`), plus the download index.

## Target and device

- `target/linux/ramips/Makefile`: `ARCH:=mipsel`, `KERNEL_PATCHVER:=6.12`.
- `target/linux/ramips/mt76x8/target.mk`:
  `SUBTARGET:=mt76x8`, `FEATURES+=usb ramdisk small_flash`, `CPU_TYPE:=24kc`,
  `DEFAULT_PACKAGES += kmod-mt7603 wpad-basic-mbedtls swconfig`.
- `profiles.json` (25.12.6) for `glinet_gl-mt300n-v2`:
  `arch_packages = mipsel_24kc`, default packages include `apk-mbedtls`,
  `dnsmasq`, `firewall4`, `kmod-mt7603`, `wpad-basic-mbedtls`, `swconfig`
  (no `opkg`); `device_packages = [kmod-usb2, kmod-usb-ohci]`;
  `file_size_limits.image = 16449536` (0xfb0000).
- Images: `squashfs-sysupgrade.bin` **6,095,142 B (~5.8 MiB)**,
  `initramfs-kernel.bin` 6,008,697 B.

## DTS — `target/linux/ramips/dts/mt7628an_glinet_gl-mt300n-v2.dts`

- `fixed-partitions`: `u-boot` `0x0 0x30000` (ro), `u-boot-env` `0x30000 0x10000`
  (ro), `factory` `0x40000 0x10000` (ro, nvmem eeprom@0 0x400 + mac@4 0x6),
  `firmware` `0x50000 0xfb0000` (compatible `denx,uimage`).
- USB: `gpio-export` node `usb` on GPIO 11 (active high) — VBUS is
  software-controlled; `&uart1` enabled (console).
- LEDs GPIO 42/43/44, buttons GPIO 38/0/3.

## Package availability (mipsel_24kc, 25.12.6 index)

Sizes as listed by the package index (`.apk`, compressed):

| package | size |
|---|---|
| kmod-wireguard (6.12.112-r1) | 31.4 KB |
| kmod-usb-storage | 24.9 KB |
| kmod-usb-storage-uas | 9.5 KB |
| wireguard-tools | 26.1 KB |
| travelmate 2.4.9-r7 | 21.4 KB |
| mwan3 2.12.0-r3 | 23.0 KB |
| stubby 0.4.3-r3 | 19.1 KB |
| dnscrypt-proxy2 2.1.15 | 4859 KB |
| mptcpd / mptcpize 0.13 | 39.4 / 15.3 KB |
| kmod-fs-ext4 | 274.8 KB |
| dnsmasq-full | 198.6 KB |

`opennds` is not in the index; `wifidog`, `coova-chilli`, `apfree-wifidog` are.

## MPTCP is not built

- `target/linux/generic/config-6.12` line 3776: `# CONFIG_MPTCP is not set`.
- `downloads.openwrt.org/releases/25.12.6/targets/ramips/mt76x8/config.buildinfo`
  contains **zero** `MPTCP` strings, so the subtarget adds no override:
  stock 25.12 mt76x8 kernels have no MPTCP at all, even though the
  `mptcpd`/`mptcpize` userspace packages exist in the feed.
- Kernel modules in the feed are versioned `6.12.112-r1` (kmod ABI is pinned to
  the release kernel).

## Package manager

`USE_APK` exists as a build option (`config/Config-build.in`) and both
`package/system/apk` and `package/system/opkg` exist in the tree, but the
25.12.6 mt76x8 device profile ships `apk-mbedtls` and no `opkg` in
`default_packages` — 25.12 is an apk-based release in practice.

## Techdata (OpenWrt wiki, retrieved via search snippet — the wiki itself is

Anubis-gated and returned a bot page on direct fetch)

- `openwrt.org/toh/hwdata/gl.inet/gl.inet_gl-mt300n_v2`: MT7628, 2x2:2 2.4 GHz,
  mt76 driver, 1x USB 2.0 + 1x µUSB power, Supported Current Rel 25.12.2,
  OpenVPN performance 11, WireGuard performance 45.

## Contradictions / caveats

> CONTRADICTION: the same techdata page shows "OpenVPN performance 23 /
> Wireguard performance 68" in its *field description* block (the template's
> example values) while the actual dataentry fields say 11 / 45. Treat 11/45 as
> the device's values; both are vendor-class estimates, not measurements
> (see [mt7628-throughput](mt7628-throughput.md)).

- The wiki is bot-gated for direct fetches; DTS/Makefile/`profiles.json` were
  preferred wherever they could answer the question.
