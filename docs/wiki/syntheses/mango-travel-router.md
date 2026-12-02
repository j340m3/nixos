# Synthesis: Mango as a battery travel router — Liminix vs OpenWrt 25.12

Device: GL.iNet GL-MT300N-V2 "Mango" — MT7628NN 580 MHz, 128 MB DDR2, 16 MB NOR,
1x USB 2.0, 1 WAN + 1 LAN 100 Mbit, one 2.4 GHz 2x2:2 radio, no SD, U-Boot,
`mipsel_24kc`. Researched 2026-12-02; upstream state: Liminix `e30be0f0`
(2026-11-12), OpenWrt 25.12.6 (kernel 6.12.112), travelmate 2.4.9-r7, OMR v0.65.

## Bottom line

Use **stock OpenWrt 25.12 + travelmate**, keep the VPN optionally on, and treat
extroot as optional. Liminix is a viable *Nix-built firmware for this board as an
AP*, but it is not a travel router today: it has no WiFi-client stack, no
WireGuard, no captive-portal tooling and no generations, and its update path
cannot replace the kernel on this device. MPTCP bonding is out of reach on both
sides.

## 1. What Liminix gives on this exact device

Sources: [liminix-glm300n-v2](../sources/liminix-glm300n-v2.md),
[liminix-on-mt7628](../concepts/liminix-on-mt7628.md).

- **Kernel**: 5.15.137, from `pkgs/openwrt` default (OpenWrt 23.05.2) + ramips
  patches. The repo *has* a 25.12/6.12.113 source set, used by `gl-mt300a`, but
  this device has not been switched.
- **WiFi**: `mt7603e` + `mt7628_e2.bin` from `openwrt/mt76` — same driver and
  firmware as OpenWrt, so RF behaviour should be equivalent. AP via hostapd.
  **STA does not exist**: no `wpa_supplicant` in the tree.
- **Flash**: 15.7 MiB `firmware` partition at `0x050000`, 64 KiB erase, root
  `/dev/mtdblock5`; monolithic `firmware.bin` (kernel+FDT+rootfs) flashed from
  U-Boot TFTP or the vendor UI; `squashfs` default, `jffs2` alternative.
- **Image size**: not published; the CI job exists
  (<https://build.liminix.org/job/liminix/build/gl-mt300n-v2>) but no size is
  listed and a local build was out of scope. For scale, OpenWrt's comparable
  image is 5.8 MiB of the same 15.7 MiB partition.
- **USB**: storage + ext4/SCSI built in; no extroot feature, but booting from
  `/dev/sda1` is an in-tree example (`examples/recovery.nix`). No RNDIS/cdc_ether
  (no phone tethering), only the E3372 modem path.
- **WireGuard**: absent — no service, no `WIREGUARD` kernel symbol, no wg
  tooling in-tree. Must be authored.
- **Service templates**: s6-rc services via `config.system.callService`; there is
  no template for a WiFi client, a tunnel, a portal login, or a
  "wait-for-uplink" ordering. This repo's NixOS aspects cannot be reused.

## 2. Liminix as a flake input / cross-compile / CI / update path

- **Flake**: no `flake.nix` upstream. Either wrap with `flake-compat` and pin
  `inputs.liminix`, or consume `pkgs.liminix` from a `perSystem` package that
  builds `outputs.mtdimage`. The config is a bespoke attrset
  (`hardware`, `kernel`, `services`, `imports`), not NixOS modules.
- **Cross-compile**: internal, `mipsel-unknown-linux-musl`, gcc mips32; first
  build includes a full toolchain + patched kernel (hours). No binary cache is
  documented.
- **CI**: `ci.nix` includes `gl-mt300n-v2`, Hydra at `build.liminix.org`; useful
  as a canary, not as a substituter for your own config.
- **Update path**: `outputs.updater` → `update.sh` (min-copy-closure), `--fast`
  restarts changed services, `min-collect-garbage` prunes. **No generations, no
  rollback.** On this device it **cannot update the kernel** (raw MTD kernel),
  so any kernel change means `levitate` + reflash; `levitate` must be in the
  initial image.

## 3. OpenWrt 25.12 travel-router stack

Sources: [openwrt-25.12-mt76x8](../sources/openwrt-25.12-mt76x8.md),
[openwrt-travel-router-stack](../concepts/openwrt-travel-router-stack.md),
[travelmate](../sources/travelmate.md).

- **travelmate 2.4.9-r7** (21 KB): STA uplink manager, captive heartbeat,
  auto-add open SSIDs, `.login` curl scripts per uplink, VPN hook, mail hook.
  Single active uplink; no bonding.
- **mwan3 2.12.0** (23 KB): policy routing/health checks across interfaces
  (WAN + STA + USB tether), failover only.
- **extroot**: `block-mount` overlay pivot; use journal-less ext4, `delay_root=15`,
  expect corruption on power loss. Consumes the only USB port.
- **WireGuard**: 31 KB module + 26 KB tools; 20–35 Mbit/s; DNS must fall back to
  upstream until a handshake exists, and `rebind_protection` must be off.
- **Portal DNS**: travelmate detects and keeps the portal reachable; encrypted
  resolvers (stubby/dnscrypt-proxy2) break before login, so switch DNS on
  handshake. Related vault background:
  [captive-portal-circumvention](../concepts/captive-portal-circumvention.md).
- **MPTCP**: userspace present, kernel **not** built with MPTCP
  (`# CONFIG_MPTCP is not set` in `config-6.12`; nothing in the mt76x8
  `config.buildinfo`) → not usable without a custom kernel.
- **Package manager is apk**, not opkg (25.12 profile ships `apk-mbedtls`);
  older `opkg install` recipes are wrong.

## 4. Is MPTCP end-to-end feasible here?

No. Detail: [mptcp-bonding-requirements](../concepts/mptcp-bonding-requirements.md).

- MPTCP needs **both ends**; the only practical client-side shortcut is a
  proxy/VPS that terminates MPTCP (OMR's model), which adds a VPS dependency.
- Stock 25.12 kernel has no MPTCP; enabling it means custom kernel + custom image
  and losing release-ABI kmods.
- OMR maintainer: 16 MB flash "will not be possible"; MIPS "not supported";
  16 MB/580 MHz devices are "too slow" (#3429, #3261, #1108).
- Even with a kernel: one radio cannot present two simultaneous uplinks, and the
  CPU ceiling (~20–35 Mbit/s encrypted) is below the single-link ceiling anyway.

## 5. Measured throughput and the STA+AP cost

Sources: [mt7628-throughput](../sources/mt7628-throughput.md),
[wifi-sta-ap-single-radio](../concepts/wifi-sta-ap-single-radio.md).

- **WireGuard**: 19.4 Mbit/s (wg-bench, 23.05.5), 31.8–34.9 Mbit/s TCP /
  21.3–26.4 UDP site-to-site (schroederdennis), 25/22 Mbit/s WG+VXLAN+BATMAN
  (Gluon). Vendor techdata claims 45; treat 20–35 as real, less when the router
  is also the AP.
- **NAT**: no direct benchmark; 100 Mbit ports cap at ~94 Mbit/s and there is no
  hardware flow offload, so software NAT is not the binding limit — encryption
  and the radio are.
- **STA+AP on one radio**: legal (`iw list`: up to 4 interfaces, `#channels <= 1`,
  beacons must match) but costs "a noticeable amount of throughput" per
  travelmate. **No published percentage** — measure locally. Scanning takes the
  radio off-channel and briefly breaks the AP.

## 6. Prior art and reusable parts

- **travelmate** — the closest match; reuse its `.login` scripts and its
  uplink/portal state machine (GPL-3.0).
- **OpenWrt 25.12 + the TL-MR3020 v3 field report** — a same-SoC recipe for
  extroot, WG watchdog, DNS hotplug, fsck wrapper; directly copyable configs.
- **OMR** — architecture reference for MPTCP+VPS, not deployable here.
- **GL.iNet stock firmware** — vendor OpenWrt fork with a proprietary WiFi driver
  that supports L2 bridging/STA+AP more gracefully; zero reuse for a Nix build.
- **Liminix** — reusable pieces: device definition (DTS, flash geometry,
  swconfig VLANs, mt7603 firmware), the mtdimage/levitate/updater machinery, and
  the s6 service idiom. Everything travel-router-specific must be written.

## Hard blockers (explicit)

1. **Liminix has no WiFi client** (`wpa_supplicant` absent, no service). Without
   it the device cannot join a hotel network — the single most important feature.
2. **Liminix has no WireGuard** service or kernel symbol; authoring it is
   straightforward but untested on this target.
3. **Liminix cannot update its kernel in place** on this device (raw MTD kernel);
   updates mean `levitate` + reflash, with no generations or rollback.
4. **MPTCP is absent from the 25.12 kernel** and unsupported by OMR on
   mt76x8/16 MB; enabling it requires a custom kernel + image.
5. **Single radio** cannot do multi-channel AP+STA; AP+STA is same-channel and
   costs throughput. No second radio, no SD slot.
6. **Single USB port** is shared between extroot and any LTE/tethering dongle.
7. **No swap** on mt76x8; 128 MB RAM is workable but `apk add` and journaled
   ext4 are risky.

## Recommendation

- **Firmware**: stock OpenWrt 25.12.6 sysupgrade, no extroot initially; add
  travelmate + wireguard-tools + a `wpad` variant. Keep ~9 MiB of flash headroom.
- **Config**: travelmate uplink on the radio, AP on the same radio (accept the
  cost), WireGuard started *after* uplink with a handshake-gated DNS switch,
  `trm_vpn=0`.
- **If extroot is needed**: journal-less ext4 on USB, `delay_root=15`, offline
  `.apk` extraction, fsck wrapper, and accept that the USB port is gone for
  modems.
- **Liminix**: only if the goal is a Nix-built AP/firmware experiment. Budget the
  missing services (wpa_supplicant service, WireGuard service, DHCP-on-STA,
  portal hook) and a reflash-based update process; do not expect feature parity.
- **MPTCP**: drop it on this hardware; use failover.

## Verification plan (when hardware is in hand)

1. Flash 25.12.6, install travelmate + WG, join a WPA2 hotspot with a portal.
2. `iperf3` client→internet: AP-only, AP+STA, AP+STA+WG (three numbers).
3. `wg show` handshake gating and DNS fallback across a portal login.
4. Pull power mid-write with extroot to confirm fsck/fallback behaviour.
5. Only then decide whether the extroot and VPN complexity are worth it.
