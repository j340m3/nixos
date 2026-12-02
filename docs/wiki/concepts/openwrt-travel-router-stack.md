# OpenWrt 25.12 travel-router stack (mt76x8)

How the pieces compose on the GL-MT300N-V2 when you start from the stock
25.12.6 image: [openwrt-25.12-mt76x8](../sources/openwrt-25.12-mt76x8.md).
Package manager is **apk** (the 25.12 mt76x8 profile ships `apk-mbedtls`, no
`opkg`), so `opkg install` recipes from older forum posts do not apply.

## Baseline

- Squashfs sysupgrade image is 5.8 MiB of a 15.7 MiB partition → ~9 MiB free on
  flash for packages; `/overlay` is jffs2 on the remaining firmware partition.
- 128 MB RAM, no swap (`CONFIG_SWAP` is not set on mt76x8), single 2.4 GHz
  radio (mt76/mt7603), 1x USB 2.0, 100 Mbit ports.
- Kernel 6.12.112; kmods are ABI-pinned to that release, so an extroot must be
  re-synced with kmods after every sysupgrade.

## Uplink: travelmate

[travelmate](../sources/travelmate.md) 2.4.9-r7 (21.4 KB) is the only package
that covers the whole hotel workflow: STA uplink, captive-portal heartbeat,
auto-add of open SSIDs, per-uplink `.login` curl scripts, VPN hook, e-mail
notifications. One uplink at a time — it does not bond or load-balance.

Requires a `wpad` variant (the default `wpad-basic-mbedtls` supports STA but not
802.11r/enterprise extras), `curl` + `ca-bundle` (in deps), and a one-time
`travelmate.sh setup` (interface wizard) that creates `trm_wwan`, the firewall
zone and metric.

## Failover / multi-WAN: mwan3

mwan3 2.12.0 (23 KB) does policy routing over multiple *interfaces* with
health checks. On a single radio there is only one usable STA at a time, so
mwan3's value is limited to "STA uplink + USB tethering/LTE dongle" or
"WAN + STA". It does not aggregate bandwidth; it picks a path.

## Extroot

OpenWrt's overlay pivot (`block-mount`, `fstab` `option target /overlay`) is the
supported way to get space. Field-tested rules from a same-SoC device
([field report](../sources/openwrt-mr3020-travel-router-fieldreport.md)):

- ext4 **without journal** (`mkfs.ext4 -O ^has_journal`), else journal replay
  OOMs the boot;
- `delay_root=15` so USB is enumerated before the pivot;
- `apk add` can OOM on low RAM — extract `.apk` files offline with
  `apk extract --allow-untrusted --destination /`;
- a journal-less extroot **will** eventually corrupt on power loss; add an
  `e2fsck -p` wrapper and keep a TFTP recovery image;
- after a sysupgrade, kmods on USB must match the new kernel (or live on flash).

Cost: the single USB port is consumed. If you want a USB LTE/tethering dongle,
extroot and the modem compete for the same port (a hub is possible but USB 2.0
bus power on this board is GPIO-switched and marginal).

## WireGuard

`kmod-wireguard` 31.4 KB + `wireguard-tools` 26.1 KB; no crypto accelerator, so
20–35 Mbit/s is the realistic ceiling and a full tunnel also carries the
captive-portal problem: with `AllowedIPs = 0.0.0.0/0` the interface stays "up"
without a handshake, so DNS must fall back to the hotel resolver until a recent
handshake is confirmed. Disable dnsmasq `rebind_protection` for hotel-internal
names. Budget ~32 Mbit/s of CPU for WG, and remember the AP+STA radio is the
other bottleneck ([wifi-sta-ap-single-radio](wifi-sta-ap-single-radio.md)).

## Captive portal / DNS

- travelmate handles detection and `.login` scripts; it cannot solve portals
  with JS/captcha/device-fingerprint flows except by replaying the HTTP flow.
- `stubby` (19 KB, DoT) or `dnscrypt-proxy2` (4.9 MB) can be installed, but a
  portal that hijacks DNS will break encrypted resolvers *before* login; the
  usual pattern is "plain upstream DNS until WG handshake, then VPN DNS".
- `opennds` is not packaged for 25.12; `wifidog`/`coova-chilli` exist but are
  portal *servers*, not portal *clients*.

## MPTCP

Userspace (`mptcpd` 0.13, `mptcpize` 0.13, `mptcp` tools) is in the feed, but
the 25.12 kernel is built with `# CONFIG_MPTCP is not set` and the mt76x8
`config.buildinfo` confirms no override, so **stock images cannot do MPTCP**.
Enabling it means building a custom kernel (and then a custom image, and then
losing the ability to `apk` kmods against the release ABI). See
[mptcp-bonding-requirements](mptcp-bonding-requirements.md).

## Upgrade reality

Sysupgrade replaces the squashfs and wipes nothing on `/overlay` only if the
config is preserved; extroot survives but is the usual failure point. Because
kmods are versioned, an extroot-heavy install effectively pins you to a kernel
line unless you stage new kmods first.

## What this stack cannot do

- Bond two uplinks (single radio, no MPTCP) — at best failover.
- Exceed ~35 Mbit/s through WireGuard, ~25 Mbit/s through WG+VXLAN+BATMAN-style
  overlays.
- Serve as a portal *server* for others without extra packages.
- Run anything memory-hungry (no swap; 128 MB total, ~90 MB free at idle).
