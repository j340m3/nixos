# Field report: TL-MR3020 v3 travel router (same MT7628 SoC)

<https://forum.openwrt.org/t/tl-mr3020-v3-64mb-ram-complete-travel-router-setup-wireguard-extroot-travelmate-on-25-12-4/250982>
— posted 2026-06-10, updated 2026-10-13 after four months of travel use. Device:
TP-Link TL-MR3020 v3, MT7628, 58 MB usable RAM, 8 MB NOR, 1x USB 2.0,
OpenWrt 25.12.4/25.12.5.

This is the closest published analogue to the GL-MT300N-V2 (same SoC and
subtarget, half the RAM and flash). Findings, as reported:

## Working stack

Extroot on USB (503 MB overlay, ext4 **without journal**), WireGuard full
tunnel, AP + STA on the single radio, travelmate with 5 uplinks, DNS hotplug,
188 packages on extroot.

## Hard-won constraints

1. **`CONFIG_SWAP` is removed from mt76x8** (openwrt/openwrt#21853);
   `/proc/swaps` does not exist on official images. A custom image with swap
   worked but left too little room for `rootfs_data`; jffs2 needs ≥5 erase
   blocks (320 KB @ 64 KB erase) or the overlay silently falls back to tmpfs.
2. **ext4 without journal is mandatory** on low RAM: journal recovery at boot
   OOM-kills the box. `mkfs.ext4 -O ^has_journal`.
3. **`apk add` OOMs** on 64 MB during index processing; the workaround is
   fetching `.apk` files elsewhere and `apk extract --allow-untrusted --destination /`.
   (128 MB on the Mango is better but the same failure mode is plausible.)
4. **USB module load order**: `scsi_common` → `scsi_mod` → `sd_mod` →
   `usb-storage`, else `Unknown symbol scsi_*`.
5. **`trm_vpn=0`** when WireGuard is managed externally, or travelmate tears the
   tunnel down repeatedly.
6. **DNS during captive portal**: with `AllowedIPs = 0.0.0.0/0` the WG interface
   stays up even without a handshake, so DNS must fall back to upstream until a
   recent handshake is confirmed (`wg show … latest-handshakes`); also disable
   dnsmasq `rebind_protection` for hotel-internal FQDNs.
7. **`delay_root=15`** in fstab for USB detection at boot.
8. **CIDR required** when setting LAN IP on 25.12 (`192.168.3.1/24`).
9. Four months later: a journal-less ext4 extroot **will** be corrupted by power
   cuts; the author added an `e2fsck -p` wrapper that hijacks
   `upper/sbin/block` (fstools executes it from the internal jffs2 during
   preinit), a self-heal fallback boot, a hash manifest of ~26 config files, and
   a WPS-button clean shutdown. "You will brick it at least once" — TFTP
   recovery image kept handy.
10. Extroot upgrades: kmods on USB must match the new kernel.

## Relevance

- Confirms AP+STA + travelmate + WireGuard + extroot is *possible* on mt76x8,
  and quantifies the operational price (manual package extraction, fsck hacks,
  no swap, corruption risk).
- The Mango has 16 MB flash / 128 MB RAM instead of 8 MB / 64 MB, which removes
  the tightest constraints (jffs2 erase-block starvation, `apk add` OOM) but
  keeps: no swap, single radio, single USB port, journal-less ext4 risk.
