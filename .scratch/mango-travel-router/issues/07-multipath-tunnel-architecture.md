# 07 — Multipath tunnel architecture

Type: research
Status: resolved
Blocked by:

## Question

Post-v1: how would we combine WAN ethernet, the WiFi STA and DNS/ICMP tunnels
into one logical uplink? Compare:

- OMR-style userspace multipath tunnel (`shadow`/`glorytun`) to a fleet VPS;
- kernel MPTCP + a TCP proxy on the VPS (only TCP benefits; WireGuard/UDP
  bypasses it);
- Linux `bonding` over `tun` devices (reordering, no latency awareness).

Cover server-side proxying, per-path latency/loss handling, carriage of UDP and
WireGuard, CPU cost on a 580 MHz single core, and an x86 PoC plan. Deliver a
recommendation and a kill criterion (what measurement says "not worth it").
This is a research track, not a v1 dependency.

## Comments

- 2026-12-02: Research subagent failed with "Free usage limit reached"; returned to the frontier. Re-dispatch when quota is available.

## Answer

No single mechanism gives one uplink here, because the requirement is IP-level
carriage (WireGuard/QUIC/ICMP), not TCP. Ranking:

1. **OMR-style userspace IP tunnel (mud/glorytun) — the only complete answer.**
   One tun, one UDP flow per path, VPS endpoint + NAT. It carries WireGuard
   unchanged, measures per-path RTT/loss/rate and demotes bad paths to
   `LOSSY`/`BACKUP`, and needs no kernel patch. Cost: userspace AEAD per packet
   and no reorder buffer, so heterogeneous RTTs are repaired by inner TCP (add
   MLVPN for its reorder buffer if that hurts).
2. **MPTCP + VPS TCP proxy — not an alternative, half of the above.** Mainline
   MPTCP is TCP-only (`IPPROTO_MPTCP`, no UDP), so WireGuard bypasses the proxy;
   OMR runs glorytun alongside it for UDP/ICMP. It reassembles properly at the
   MPTCP level and is the cheapest TCP path, but on the Mango it needs a custom
   `CONFIG_MPTCP` kernel and image, and encrypting the proxy re-adds the crypto
   it was meant to avoid.
3. **Bonding over tun — reject.** `balance-rr` is the only mode that stripes one
   flow, and the kernel manual says that causes out-of-order delivery and
   retransmission; liveness is `netif_carrier_ok()` on a flag userspace sets, so
   a 30%-loss path looks healthy; no RTT/loss/weights; and there is no wire
   protocol, so the VPS needs a hand-built mirror bond.

"Shadow" is not a multipath protocol — it is Shadowsocks, a TCP proxy; it
aggregates only when MPTCP sits underneath. DNS/ICMP tunnels are not peers of
the WiFi — they ride it. They belong in the path set as backup transports
(iodine can carry WireGuard at 0.04–0.6 Mbit/s; ptunnel-ng is TCP-only), never
as aggregated capacity.

**CPU:** the board's measured ceiling is 19.4–35 Mbit/s of encrypted traffic,
CPU-bound; mud/glorytun does strictly more work per byte than in-kernel
WireGuard, and two paths cannot sum past what the core can encrypt. Expected
aggregate ≈ one good path, so this is a successor-hardware track, not a Mango
feature. v1 stays travelmate/mwan3 failover.

**PoC:** x86, two netem-shaped paths (90 Mbit/15 ms/0.2% and 25 Mbit/40 ms/1%),
four stacks (single-path baseline, mud/glorytun, MPTCP+HAProxy, bonding),
1/8-flow TCP + UDP + WireGuard, 60 s × 3, measure aggregate/best-path ratio,
p95 RTT under load, UDP loss, retransmits, failover gap and `perf` cycles/byte.
**Kill if** aggregate < 1.3× best single path, or p95 RTT > +50 ms / UDP loss >
2%, or Mango aggregate < 12 Mbit/s at >70% CPU, or no always-on fleet VPS exists.

Summary: only the OMR-style userspace IP tunnel can carry TCP, UDP and
WireGuard over one uplink with per-path health; MPTCP+proxy is TCP-only and
needs a custom kernel, and bonding over tun is rejected. On the 580 MHz Mango
the CPU ceiling means aggregation buys ≈ nothing, so keep v1 on failover and
gate the track on the x86 PoC and its kill criteria.

Wiki: `docs/wiki/syntheses/mango-multipath-tunnel.md`,
`docs/wiki/concepts/multipath-uplink-architectures.md`,
`docs/wiki/sources/mud-glorytun-multipath.md`,
`docs/wiki/sources/mptcp-kernel-and-proxy.md`,
`docs/wiki/sources/linux-bonding-over-tun.md`.
