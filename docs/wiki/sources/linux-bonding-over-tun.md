# Linux bonding over tun devices: what the driver can and cannot see

Primary sources read 2026-12-02:

- `Documentation/networking/bonding.rst` (Linux mainline; document last
  revised 2011, still the reference for modes and monitoring).
- `drivers/net/tun.c` (mainline) — carrier handling and `TUNSETCARRIER`.
- `ip-link(8)` / bonding sysfs for runtime configuration (not quoted).

## Modes that are even candidates

The bonding driver aggregates *slave netdevs*. Relevant modes:

| mode | what it does | usable over per-path tun? |
|---|---|---|
| `balance-rr` (0) | "transmit packets in sequential order from the first available slave through the last" | yes, and it is "the only mode that will permit a single TCP/IP connection to stripe traffic across multiple interfaces" |
| `active-backup` (1) | one active slave, failover only | yes, but it is failover, not aggregation |
| `balance-xor` (2) / `802.3ad` (4) | per-flow hash / LACP | 802.3ad needs an LACP peer; xor needs the far side to accept the same MAC on several paths |
| `balance-tlb`/`alb` (5/6) | adaptive per-slave load by measured speed | requires ethtool speed/duplex on the slave — a tun device has none |

`balance-rr` is the only mode that gives one flow more than one path, and the
same document states the cost plainly:

> "the striping generally results in peer systems receiving packets out of
> order, causing TCP/IP's congestion control system to kick in, often by
> retransmitting segments."

It notes `net.ipv4.tcp_reordering` (usual default 3) can be raised, that the
out-of-order fraction "is unlikely to be zero", and that UDP applications that
tolerate reordering can scale "near linearly". That is the exact trade the
travel router cannot make: WireGuard and QUIC are UDP but not reorder-tolerant
in the same way TCP is not.

## Liveness is carrier, nothing else

- "The MII monitor monitors only the carrier state of the local network
  interface… relies on the driver for carrier state information (via the
  netif_carrier subsystem)." All link-state checks are now
  `netif_carrier_ok()`; the old `use_carrier` option is obsolete and fixed at 1.
- The manual insists on *some* monitor: "It is critical that either the miimon
  or arp_interval and arp_ip_target parameters be specified, otherwise serious
  network degradation will occur during link failures."
- ARP monitoring is unsuitable here for two independent reasons: tun devices are
  point-to-point and carry no ARP, and the manual's own troubleshooting section
  warns that ARP probes sent via the bond can be answered on a different slave
  and be discarded as unsolicited.
- The tun driver's carrier is a **software flag**: `drivers/net/tun.c` handles
  `TUNSETCARRIER` and calls `netif_carrier_on()` / `netif_carrier_off()` on the
  device. Nothing in the kernel ties that flag to whether the far end of the
  tunnel is reachable, lossy or slow.

Derived consequence: a bond over `tun0..tunN` fails over only if the tunnel
daemon owning each tun also flips `TUNSETCARRIER`. A path that is up but has
30% loss, or 800 ms of bufferbloat, stays "healthy" forever. Bonding has **no
RTT, loss or bandwidth measurement** anywhere in the driver — its only inputs
are carrier and, in tlb/alb, ethtool speed.

## Server side does not exist

Bonding is a local kernel feature with no wire protocol. To make a bond over
per-path tunnels deliver one uplink, *the VPS must run the mirror image*: one
tun per path, the same bond, the same mode and the same monitoring, with the
tunnel daemon on both ends agreeing on ports and inner addresses. There is no
standard for that; each side is hand-built. By contrast MPTCP has a defined
peer role, and mud/glorytun have a server mode that terminates many paths into
one tun.

## Interaction with encryption and MTU

Bonding sits *below* the tunnel: each slave carries encapsulated packets, so
`xmit_hash_policy` and round-robin operate on the outer packets, and
`encap3+4` (which hashes inner headers) does not help — it is designed for the
opposite layering, bonding physical NICs under an encapsulation. Each tun's MTU
is independent (mud probes 576/1280-1450 bytes plus header, see
[mud-glorytun-multipath](mud-glorytun-multipath.md)), so the bond MTU is the
minimum of the paths, and a path that renegotiates MTU silently changes it.

## Verdict for this use

Bonding gives **reordering plus failover**, with path health reduced to a
boolean that userspace must maintain, no latency awareness, no backup/weight
semantics beyond active-backup, and a hand-built far end. It is the weakest of
the three options and is best treated as a negative control in a PoC.
