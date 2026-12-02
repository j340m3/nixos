# Synthesis: post-v1 multipath uplink for the Mango

Question: how would WAN ethernet, WiFi STA and DNS/ICMP tunnels become one
logical uplink, and is it worth building? Mechanism pages:
[multipath-uplink-architectures](../concepts/multipath-uplink-architectures.md),
[mud-glorytun-multipath](../sources/mud-glorytun-multipath.md),
[mptcp-kernel-and-proxy](../sources/mptcp-kernel-and-proxy.md),
[linux-bonding-over-tun](../sources/linux-bonding-over-tun.md).

## Bottom line

**Do not build this into v1.** Post-v1, the only architecture that can carry
*all* traffic (TCP, QUIC, WireGuard, ICMP) over one uplink with per-path health
is the **OMR-style userspace IP tunnel (mud/glorytun) to a fleet VPS**. MPTCP +
a VPS TCP proxy is a TCP-only fast path, not an alternative — OMR itself runs it
*alongside* glorytun for UDP/ICMP. Bonding over tun is rejected: reordering, no
latency awareness, carrier-only liveness, no wire protocol.

On the Mango specifically, the expected gain is **approximately zero**: the
580 MHz single core is already the bottleneck at 19-35 Mbit/s of encrypted
traffic, and two paths cannot sum past what the CPU can encrypt. This is a
hardware-upgrade research track, not a software feature for this board.

## Recommendation (in order)

1. **v1 stays failover.** travelmate/mwan3, one active uplink, WireGuard
   optional. No aggregation, no VPS dependency.
2. **Research track: option A, mud/glorytun shape.** One tun, one UDP flow per
   path, VPS endpoint + NAT. Reasons: L3 carriage (WireGuard works unchanged),
   per-path RTT/loss/rate with `LOSSY`/`BACKUP` states, no kernel patches, no
   custom image.
   - Path ranking: WAN ethernet primary, WiFi STA primary (when it is a
     distinct upstream), DNS/ICMP transports **backup only**. A DNS tunnel is a
     transport over the WiFi, not a third uplink.
   - If TCP throughput on heterogeneous RTTs disappoints, the fallback is
     MLVPN (reorder buffer + loss/latency tolerance) or MPTCP for TCP plus the
     tunnel for the rest — i.e. the OMR two-stack shape.
3. **Do not treat "shadow" as a multipath protocol.** In OMR, "shadow" is
   Shadowsocks, a TCP proxy; it only aggregates when MPTCP is underneath it.
4. **MPTCP only on hardware that has it.** The Mango needs `CONFIG_MPTCP` off →
   custom kernel + custom image + lost ABI kmods. It is not the v1 or post-v1
   path for this device.
5. **Server side:** one always-on VPS from the fleet. Budget: tunnel endpoint +
   NAT, an authoritative subdomain for iodine, raw-socket permission for
   ptunnel-ng, and monitoring of the tunnel as a single point of failure. The
   router is useless without it, which is a product decision, not a technical
   one.

## x86 PoC plan (before touching the Mango)

Goal: decide with numbers whether aggregation beats failover, independent of
the weak SoC.

**Topology (one x86 host, namespaces or VMs):**

- router-side VM with two WAN netns:
  - `wan0` — 90 Mbit, 15 ms, 0.2% loss (ethernet-like);
  - `wan1` — 25 Mbit, 40 ms ± 10 ms jitter, 1% loss (2.4 GHz STA-like);
- `vps` VM with a public-side netns for the destination; `tc netem` on both
  router egresses;
- optional `wan2` — 1 Mbit, 200 ms, 5% loss, to model an iodine/ICMP transport
  and confirm it stays in backup.

**Runs, same workload each time:**

| # | stack | notes |
|---|---|---|
| 0 | single path, no tunnel | baseline goodput / RTT |
| 1 | mud/glorytun, both paths | aggregation + failover |
| 2 | MPTCP + HAProxy `mptcp@` | TCP only; UDP left single-path |
| 3 | MPTCP + HAProxy + WireGuard wrapped in wstunnel | cost of forcing UDP through the TCP proxy |
| 4 | bonding `balance-rr`, then `active-backup` | negative control |

**Workload:** `iperf3` 1 TCP flow, 8 TCP flows, 20 Mbit UDP, WireGuard
throughput; 60 s each, 3 repetitions; pull `wan1` at t=20 s in one run to time
failover and count lost packets.

**Metrics:** aggregate goodput (× best single path), per-flow goodput, UDP
loss/jitter, p50/p95 RTT under load (`ping` + `ss -ti`), TCP retransmits and
reordering, failover gap in ms, and `perf stat` cycles/byte for the tunnel
process. `perf` cycles/byte × 580 MHz is the only honest way to project the
Mango without waiting for hardware.

**Decision gate:** only if run 1 clears the kill criterion below does it make
sense to port anything to the Mango (or to specify it for a successor device).
Then repeat run 1 on the Mango and compare against the projection.

## Kill criterion

Kill the aggregation track if **any** of these holds after the PoC:

1. **Throughput:** with both paths healthy, aggregate goodput is **< 1.3×**
   the best single path for the 1-flow *or* the 8-flow TCP test. (Two
   independent paths should give more than 30%; below that, the VPS dependency
   and complexity buy nothing.)
2. **Latency:** p95 RTT under load on the aggregate exceeds the best path's
   p95 by **more than 50 ms**, or UDP loss exceeds **2%** while the best single
   path is under 0.5%. Aggregation that makes interactive traffic worse is a
   failover product with extra steps.
3. **Hardware:** on the Mango (or from the cycles/byte projection), aggregate
   throughput is **< 12 Mbit/s while the tunnel uses > 70% of the core**. That
   is below one good WiFi path; the CPU, not the uplink, is the wall.
4. **Operations:** no always-on fleet VPS is available. A travel router whose
   uplink dies with the VPS is a worse product than failover.

If (1) or (2) fires, the answer is "failover is the correct architecture; keep
mwan3/travelmate". If only (3) fires, keep the research track but move it to
the successor-device requirements (two independent paths, ≥64 MB flash, AES or
a faster core) rather than dropping the idea.

## What would change this answer

- A second genuinely independent high-capacity path (LTE/5G dongle) on a
  device whose CPU is not the bottleneck.
- Multicast/QUIC multipath (MQVPN-style) maturing enough to replace the
  UDP-tunnel half without a userspace crypto cost.
- Fleet VPS capacity already paid for, making the operational objection
  disappear.

## Provenance note

Throughput anchors are third-party measurements on this exact board
([mt7628-throughput](../sources/mt7628-throughput.md)). OMR's Pi figures and
vendor throughput claims are author/vendor statements, labelled as such. The
projection to 580 MHz is inference and is explicitly what the PoC replaces with
measurement.
