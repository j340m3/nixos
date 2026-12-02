# MPTCP bonding: what it actually requires

Sources: [openwrt-25.12-mt76x8](../sources/openwrt-25.12-mt76x8.md),
[openmptcprouter](../sources/openmptcprouter.md),
[mt7628-throughput](../sources/mt7628-throughput.md), and the vault's existing
[MPTCP defaults/check/disable](mptcp-defaults-check-disable.md).

## End-to-end requirement

MPTCP is not a router feature; it is an end-to-end transport. To aggregate
bandwidth you need **both** endpoints to speak MPTCP:

1. the router must run MPTCP-capable sockets and a path manager (`CONFIG_MPTCP`,
   `ip mptcp`), and
2. the *far* end must too — either the destination server, or a proxy/VPN
   concentrator that terminates MPTCP on the client side and re-originates
   plain TCP to the internet (this is exactly OMR's VPS design).

Without (2), a router-side MPTCP stack does nothing for arbitrary traffic. This
is why "install mptcpd on OpenWrt" is not a solution: `mptcpd` is a path-manager
daemon for *local* endpoints, and `mptcpize` only makes a local binary request
MPTCP per socket.

## Kernel availability on this target

- Upstream Linux has MPTCP since 5.6, `CONFIG_MPTCP` defaults to `n` in
  OpenWrt's generic `config-6.12` (`# CONFIG_MPTCP is not set`, line 3776).
- The 25.12.6 ramips/mt76x8 `config.buildinfo` contains **no** MPTCP symbol at
  all, i.e. the subtarget neither enables nor disables it beyond the generic
  default → disabled.
- `git.openwrt.org` has no MPTCP backport for 6.12 in this target; enabling it
  requires a custom kernel build (and therefore a custom image, since
  `kmod-*` packages are ABI-keyed to `6.12.112-r1`).

## CPU / memory budget

MPTCP adds per-subflow state and a scheduler decision per packet on top of
whatever encryption sits underneath. Reference points on the same core class:

- WireGuard alone: 19.4–35 Mbit/s (single stream, no aggregation);
- WG + VXLAN + BATMAN_V (Gluon): 25/22 Mbit/s on the same board;
- OMR tuning notes assume irqbalance/RPS only pay off on 4+ cores.

A 580 MHz single-core MIPS with no AES instruction does not have the headroom to
run two encrypted subflows *and* come out ahead of one. Aggregation only helps
when the bottleneck is the uplink, never when it is the router CPU.

## Flash / packaging budget

- OMR maintainer on 16 MB devices: "16MB will not be possible", "not enough flash
  for a complete image" (#3429, #3261). OMR images are ≥32 MB class.
- Stock 25.12 image is already 5.8 MiB of 15.7 MiB; the MPTCP toolchain plus
  Shadowsocks/glorytun/MQVPN plus a second full network stack does not fit with
  any margin, and there is no SD slot to fall back to.

## Verdict

MPTCP bonding on the Mango is **not feasible as a product**:

- needs a custom kernel (no supported path), plus a VPS-side MPTCP endpoint;
- needs more flash than the device has (16 MB, no SD);
- needs more CPU than the device has, and gains nothing because the single
  2.4 GHz radio and 100 Mbit ports cap throughput below the CPU ceiling anyway;
- and even then a single radio cannot present two independent uplinks
  simultaneously (see [wifi-sta-ap-single-radio](wifi-sta-ap-single-radio.md)).

The realistic substitute is failover: one active uplink, `mwan3` or travelmate
priority switching, WireGuard for privacy. If bonding is the actual goal, it
belongs on a device with two independent WAN paths and ≥64 MB flash
(e.g. an MT7621 board with SD, per OMR's own guidance) or on the VPS side.
