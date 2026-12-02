# OpenMPTCProuter (OMR)

Sources read 2026-12-02: <https://www.openmptcprouter.com/> (release notes),
<https://github.com/Ysurac/openmptcprouter> (README), and maintainer replies in
issues #1643, #3261, #3429, #1108.

## Architecture

OmR = OpenWrt router side + a **VPS side** that terminates MPTCP. README: "use
MultiPath TCP (MPTCP) to aggregate multiple Internet connections", built from
OpenWrt, MPTCP, Shadowsocks and Glorytun; newer releases add MQVPN (multipath
QUIC, default since v0.64). The VPS does aggregation/encryption, so the router
only ever needs *one* working WAN path at a time plus the tunnel.

## v0.65 (2026-11-04) facts

- Built **only with kernel 6.18** (6.18.59) on router and VPS; 5.15 images
  dropped for this release line.
- New MPTCP BPF schedulers (ECF, BLEST, overflow), reserved ports and memory
  tuning, runtime state moved to `/var/state` to cut flash writes.
- Device images are enumerated per release (GL-MT2500, GL-X3000/XE3000,
  GL-MT5000, Turris Omnia, NanoPi R3S, BPI R4 Pro, x86, RPi, WRT3200…).
  **No mt76x8 / MT7628 image.**
- VPS requirements: a Debian/Ubuntu VPS with root; the install script replaces
  the VPS kernel with the OMR kernel, so the router is only half the system.

## Maintainer statements on small MIPS hardware

- #3429 (ZBT WG1602, MT7621-class, 16 MB flash): *"This device have a small flash
  (and quite slow CPU) … 16MB will not be possible I think but should be ok for
  32MB version"*.
- #3261 (MikroTik RBM33G, 16 MB flash): *"It's quite the same CPU as Edgerouter
  X, it's really too slow and there is not enough flash for a complete image."*
- #1108: *"MIPS is not supported by OpenMPTCProuter, and CPU is too slow"* —
  quoted by a user relaying the maintainer's position; the general guidance is
  the "Create image for unsupported platform" wiki page, self-built.
- #1643 (hEX, 16 MB): *"With only 16MB flash this seems really difficult."*

## User manual and FAQ facts (fetched 2026-12-02)

From `openmptcprouter-feeds/doc/USER-MANUAL.md` (HEAD `a09d5390`) and the wiki
FAQ. These are vendor documentation, not measurements.

**Data path.** Default proxy is Shadowsocks-libev for TCP, default VPN is
glorytun for UDP/ICMP; "both use MPTCP to aggregate links". V2Ray/XRay can
carry UDP over MPTCP; "glorytun UDP" and MLVPN "aggregate without MPTCP".
Shadowsocks has a per-instance **Enable MPTCP** switch, and the manual notes
the 2022-blake3 cipher is the only one in shadowsocks-rust.

**Tunnel options exposed in LuCI.**

- Glorytun TCP: MPTCP toggle on the tunnel's own connection, multiqueue,
  timeout default 10 s.
- Glorytun UDP: dynamic rate detection, key rotation default 7 days, clock
  tolerance 10 min, keepalive 25 s.
- MLVPN: reorder buffer 128 packets, loss tolerance 50, latency tolerance
  300 ms, encryption can be disabled.
- MQVPN (multipath QUIC): nine schedulers (weighted LB, min RTT, weighted RTT,
  weighted round robin, backup, backup+FEC, RAP, redundant), BBR2 default,
  Reed-Solomon FEC, optional reorder buffer with per-protocol profiles.

**Path policy.** Per-WAN weight (default 100, max 256), cost, "additional
latency" padding in ms, MPTCP role Enabled/Disabled/Master/Backup. MPTCP
defaults: max 3 subflows, 4 retransmission intervals, `add_addr_accepted` 1,
blackhole timeout 3600 s, close timeout 60 s. The tracker marks a link down
only after N consecutive failures, with separate latency and loss thresholds
for "failing" and (stricter) "healthy", plus a "server test" that confirms the
VPS is unreachable from every other path too.

**FAQ statements.**

- Author's own speed claims: ~85.5 Mbit/s on a Raspberry Pi 3B (100 Mbit port
  limited), ~150 Mbit/s on a 3B+ "due to CPU capacity".
- The path manager supports at most 8 addresses per host.
- "MPTCP is filtered somewhere on the network… disable ShadowSocks and enable
  Glorytun UDP or MLVPN, they don't use MPTCP and can aggregate connection."
- "Cisco ASA can block Multipath TCP."

## Implication for GL-MT300N-V2

Three independent blockers, each sufficient on its own:

1. no prebuilt image for mt76x8, and self-building is explicitly "difficult";
2. 16 MB flash vs an image the maintainer says needs ≥32 MB;
3. 580 MHz single-core MIPS without AES acceleration, which OMR's
   encrypted tunnel cannot afford (OMR tuning notes treat irqbalance/RPS as
   necessary on 4+ cores).

The VPS dependency also means the travel router is useless without a
reachable, correctly built VPS — a different product from "router that gets you
online in a hotel".
