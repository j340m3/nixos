# OpenWrt 25.12 package facts: cryptsetup, jose, tang (mipsel_24kc)

Feed evidence read 2026-12-02 from `downloads.openwrt.org` release **25.12.6**
(ramips/mt76x8, `arch_packages = mipsel_24kc`, **apk** packages) and from the
`openwrt/packages` branch `openwrt-25.12`.

Feed layout: the base feed is
`releases/25.12.6/packages/mipsel_24kc/base/`; cryptsetup/jose/tang live in
`releases/25.12.6/packages/mipsel_24kc/packages/`; kernel modules live in
`releases/25.12.6/targets/ramips/mt76x8/kmods/6.12.112-1-a846a534…/`.

## What is packaged (measured from the directory index)

| package | version | `.apk` size | installed size¹ | depends |
|---|---|---|---|---|
| `cryptsetup` | 2.8.0-r1 | 285.6 KB | 624,640 B | libc, libblkid1, libuuid1, libpopt0, **lvm2**, **libdevmapper**, libjson-c5, kmod-crypto-user |
| `cryptsetup-ssh` | 2.8.0-r1 | 24.2 KB | 143,360 B | +libssh |
| `jose` (CLI) | 11-r6 | 16.3 KB | 71,680 B | libc, libjose |
| `libjose` | 11-r6 | 32.7 KB | 143,360 B | libc, zlib, jansson4, libopenssl3, libpthread |
| `tang` (server) | 15-r1 | 12.0 KB | 92,160 B | libc, libhttp-parser, jose |
| `curl` | 8.23.0-r1 | 73.0 KB | 204,800 B | libcurl4 |
| `libcurl4` | 8.23.0-r1 | 234.5 KB | 471,040 B | — |
| `lvm2` | 2.03.33-r2 | 827.1 KB | 2,181,120 B | libdevmapper, readline, ncurses, libaio |
| `libdevmapper` | 1.02.207 | 135.8 KB | 348,160 B | kmod-dm |
| `bash` | 5.3-r5 | — | 686,080 B¹ | — |

¹ Installed sizes are from the **24.10.4** opkg `Packages` metadata because the
25.12 index is in the binary apk `packages.adb` format. Versions are identical
for cryptsetup 2.8.0-r1, jose 11-r6, tang 15-r1, curl 8.23.0-r1, so the
figures are close but are *not* a 25.12 measurement.

Kernel modules (`.apk` sizes, 25.12.6 kmod feed): `kmod-dm` 91.8 KB,
`kmod-crypto-user` 18.2 KB, `kmod-crypto-xts` 3.9 KB, `kmod-crypto-essiv`
4.7 KB, `kmod-crypto-sha256` 4.7 KB, `kmod-crypto-cbc` 2.2 KB, `kmod-loop`
11.7 KB. `cryptsetup` already depends on `kmod-crypto-user`; the rest must be
added explicitly.

**Flash budget:** cryptsetup's dependency closure (cryptsetup + lvm2 +
libdevmapper + libblkid/libuuid/libpopt/libjson-c + kmods) is ≈ 3.3 MB
installed, before jose/curl/bash. The 25.12.6 squashfs sysupgrade image is
5.8 MiB of the 15.7 MiB firmware partition
([openwrt-25.12-mt76x8](openwrt-25.12-mt76x8.md)), so it fits, but it is the
largest single decision in this ticket.

## What is *not* packaged (measured: full feed listing)

- **`clevis` is absent** from the 25.12.6 `mipsel_24kc` feed (all feeds
  searched: base, packages, luci, routing, telephony), and there is no
  `clevis` Makefile in `openwrt/packages` at `openwrt-25.12` (`utils/clevis`,
  `net/clevis` both 404). Same for 24.10.4 and 23.05.5 feeds.
- **`luksmeta` is absent.** Clevis' LUKS integration uses it (or LUKS2 tokens).
- `jose` **is** packaged with a CLI (`jose jwk gen|thp|exc|use`, `jose jws
  ver`, `jose jwe enc|dec`), which is the same dependency the clevis Tang pin
  scripts use.

## Build configuration of the OpenWrt cryptsetup package

`utils/cryptsetup/Makefile` (`openwrt-25.12`):

```
CONFIGURE_ARGS += --with-default-luks-format=LUKS2 \
                  --with-luks2-lock-path=/var/run/cryptsetup \
                  --with-crypto_backend=kernel
CONFIGURE_ARGS += --disable-ssh-token
```

So on 25.12: default format is **LUKS2**, userspace crypto goes through the
kernel crypto API (hence `kmod-crypto-user`), and LUKS2 locking needs
`/var/run/cryptsetup`. No PBKDF memory override is passed at build time, so
upstream defaults apply — see
[cryptsetup LUKS2 PBKDF memory](cryptsetup-luks2-pbkdf-memory.md).

## Tang server package (no systemd needed)

`utils/tang/files/tang.init` is a procd service that, on first start, runs
`tangd-keygen /usr/share/tang/db` if the key directory is empty, then:

```
procd_set_param command /usr/sbin/tangd -p "${port}" -l /usr/share/tang/db
procd_set_param user tang
```

Default `port` is 9090. This is the **standalone** Tang mode (`-l`, `-p`), not
systemd socket activation — the upstream man page documents exactly this mode
([tang protocol and clevis pins](tang-protocol-clevis-pins.md)). Relevance for
the Mango: the Tang *server* is a fleet/VPS service, but it can also be run on
an OpenWrt box if ever needed.

## Package-manager consequence

25.12 uses `apk`; a package that is not in the release feed requires building
against the 25.12 SDK (`apk add` cannot pull a 24.10 `.ipk`). This is why
"port clevis" means "write a Makefile and rebuild", not "copy a package".
