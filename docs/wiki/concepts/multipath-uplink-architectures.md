# Multipath uplink architectures: mud/glorytun vs MPTCP+proxy vs bonding

Compiled 2026-12-02 for the Mango travel-router question ("combine WAN
ethernet, WiFi STA and DNS/ICMP tunnels into one logical uplink"). Facts and
citations per mechanism live in
[mud-glorytun-multipath](../sources/mud-glorytun-multipath.md),
[mptcp-kernel-and-proxy](../sources/mptcp-kernel-and-proxy.md),
[linux-bonding-over-tun](../sources/linux-bonding-over-tun.md) and
[openmptcprouter](../sources/openmptcprouter.md). Device numbers:
[mt7628-throughput](../sources/mt7628-throughput.md),
[mptcp-bonding-requirements](mptcp-bonding-requirements.md).

## 1. What the requirement actually is

"One logical uplink" needs four properties, and they are not equally hard:

1. **Carriage** — every protocol the LAN emits must survive: TCP, QUIC/UDP,
   WireGuard (UDP), ICMP, and the router's own DNS.
2. **Path set** — use path A when only A works, path B when only B works, and
   both when both are good.
3. **Health** — decide per path, continuously, from RTT and loss, not from a
   cable being plugged in.
4. **Return path** — the far end must accept the same multipath connection and
   re-originate ordinary traffic.

Only (4) forces a server component; (1) is what eliminates MPTCP as a complete
answer.

## 2. Topology correction: DNS/ICMP tunnels are not peers of the WiFi

A DNS tunnel runs *over* the hotel WiFi (or over the ethernet WAN). It is a
different **transport on the same last-mile link**, not a third independent
uplink. Aggregating it with the WiFi it rides on adds latency to traffic that
already fits through the WiFi; it cannot add capacity that the radio does not
have. The same is true of ptunnel-ng over ICMP.

So the real structure is:

- **primary paths**: WAN ethernet and WiFi STA (the only two with independent
  bottlenecks, and even those may share a hotel uplink);
- **fallback transports**: DNS (iodine), ICMP (ptunnel-ng), TCP/CONNECT,
  WebSocket — used when a portal blocks everything else, never aggregated for
  throughput.

Carriage limits inside the fallback tier:

- **iodine** is IP-over-DNS, so it can carry WireGuard — at 0.04-0.6 Mbit/s
  typical and 20-100 ms RTT ([dns-tunnel-tools](../sources/dns-tunnel-tools.md)).
- **ptunnel-ng** forwards TCP only, so it cannot carry WireGuard at all
  ([icmp-udp-tcp-tunnels](../sources/icmp-udp-tcp-tunnels.md)).
- A fallback transport therefore belongs in the path set as `backup`, with a
  policy "only when no primary path passes traffic", which both mud and MPTCP
  can express and bonding cannot (active-backup is the closest, but it has no
  notion of "degraded").

## 3. The three architectures

### A. Userspace multipath IP tunnel (mud/glorytun) to a VPS

Router runs one tun; the daemon opens one UDP flow per WAN path to the VPS and
spreads **whole IP packets** across paths. The VPS decapsulates into one tun and
NATs to the internet. Scheduler: weighted random over measured per-path rate;
paths with RTT/loss beyond policy become `LOSSY` or `BACKUP`; MTU is probed per
path ([mud-glorytun-multipath](../sources/mud-glorytun-multipath.md)).

- Carries everything, including WireGuard, unchanged (it is an L3 tunnel).
- No kernel patches; a tun device and libsodium.
- No reorder buffer, no FEC, no retransmission: inner TCP absorbs reordering.
- Server side is a daemon + NAT, not a proxy; there is no per-connection state
  to terminate, so it also carries the router's own ICMP/DNS.

### B. Kernel MPTCP + TCP proxy on the VPS

Router intercepts TCP (TPROXY) into a proxy client that opens **MPTCP** sockets
to the VPS; the VPS terminates MPTCP (HAProxy `mptcp@`, or Shadowsocks with
MPTCP) and dials plain TCP. UDP is not part of MPTCP at all
([mptcp-kernel-and-proxy](../sources/mptcp-kernel-and-proxy.md)).

- Excellent for bulk TCP when the kernel has MPTCP: reassembly is at the
  MPTCP data-sequence level, so reordering is repaired properly rather than by
  inner retransmits.
- WireGuard/UDP/ICMP bypass the proxy; they must run over one path, or over a
  *second* tunnel. OMR therefore pairs MPTCP (TCP) with glorytun (UDP/ICMP) —
  option B is literally half of option A's deployment.
- Requires `CONFIG_MPTCP`; OpenWrt 25.12 ships it **off**, so the Mango needs a
  custom kernel and loses release-ABI kmods.
- Encrypting the proxy (needed on a hostile LAN) restores the per-byte crypto
  cost that MPTCP was supposed to avoid; plaintext means the VPS sees LAN
  cleartext.

### C. Linux bonding over per-path tun devices

`bond0` over `tun0..tunN`, `balance-rr` for striping or `active-backup` for
failover ([linux-bonding-over-tun](../sources/linux-bonding-over-tun.md)).

- The only mode that stripes a single flow is `balance-rr`, whose documented
  cost is out-of-order delivery and TCP retransmission.
- Liveness is `netif_carrier_ok()`; the tun driver's carrier is a userspace
  flag (`TUNSETCARRIER`), so a lossy or bufferbloated path looks perfect.
- No RTT/loss/bandwidth measurement, no weights, no backup role.
- No wire protocol: the VPS needs a hand-built mirror bond. It is a home-made
  multipath tunnel without crypto, sequencing or health.

## 4. Comparison

| property | A. mud/glorytun | B. MPTCP + TCP proxy | C. bonding over tun |
|---|---|---|---|
| TCP | yes | yes (native reassembly) | yes, with reordering |
| UDP / QUIC | yes | **no** | yes, reordered |
| WireGuard | yes, unchanged | **no** (UDP) | yes, encapsulated |
| ICMP | yes | no | yes |
| Router kernel work | none (tun) | `CONFIG_MPTCP` custom kernel | `bonding` module + N tuns |
| Server-side role | tunnel endpoint + NAT | TCP proxy (HAProxy/SS) | hand-built mirror bond |
| Per-path RTT | measured (mud stat + echo) | per-subflow TCP RTT, scheduler coarse | none |
| Per-path loss reaction | exceeds `loss_limit` → path skipped | retransmits, `stale_loss_cnt` | none until carrier drops |
| Reordering | passed to inner TCP | repaired by MPTCP DSN | passed, worst case |
| Backup / weights | `BACKUP` status, rate weights | endpoint `backup` flag, weights | active-backup only |
| Encryption | built in (AEAD) | only if the proxy encrypts | whatever the tun daemon does |
| Works with DNS/ICMP transport as backup | yes (any UDP path) | only if the transport is TCP-shaped | yes, if carrier is faked |

## 5. CPU on a 580 MHz single core

Measured anchors on this board: WireGuard **19.4 Mbit/s** (wg-bench, same
device both ends), 31.8-34.9 Mbit/s site-to-site TCP, 25/22 Mbit/s with
WG+VXLAN+BATMAN ([mt7628-throughput](../sources/mt7628-throughput.md)). The
vendor's 45 Mbit/s is not reproduced. All of these are CPU-bound, not
port-bound.

What each design adds per byte:

- **A** pays AEAD in userspace (ChaCha20-Poly1305 — no AES-NI, so AEGIS-256 is
  not selectable), one extra copy tun→userspace→UDP, a per-packet scheduler
  lookup and per-path MTU probes. That is strictly *more* work per byte than
  in-kernel WireGuard, so the realistic ceiling is **at or below the 19-35
  Mbit/s band**. (Inference, not measurement — the PoC below measures it.)
- **B** pays kernel MPTCP per-subflow state and a proxy process; with an
  encrypted proxy it pays AEAD too. Without encryption it can approach plain
  forwarding, which is why it is the only variant that could exceed 40 Mbit/s
  on this SoC — but then it carries only TCP and the VPS sees cleartext.
- **C** pays the tunnel daemons plus bonding, and gains nothing the daemons do
  not already do.

The decisive point is not which is cheaper; it is that **aggregation only helps
when the uplink is the bottleneck**. On the Mango the CPU is the bottleneck:
the radio delivers roughly 20-40 Mbit/s and the encrypted stack already costs
about two thirds of the CPU at 20 Mbit/s
([mt7628-throughput](../sources/mt7628-throughput.md)). Two paths cannot sum to
more than the CPU can encrypt, so the expected aggregate is ≈ one good path.
For scale, OMR's author reports ~85 Mbit/s on a 1.2 GHz quad-core A53 (Pi 3B)
and ~150 Mbit/s on a 3B+, both CPU-limited
([openmptcprouter](../sources/openmptcprouter.md)) — a single 580 MHz MIPS24Kc
sits far below that.

## 6. Which one wins on the requirement

- If the requirement is interpreted strictly — **all** traffic, including
  WireGuard, over **one** uplink with per-path health — only **A** satisfies it
  alone. B is TCP-only and needs a second mechanism for the rest; C has no
  health model and no far end.
- If only TCP matters and the device already has an MPTCP kernel, **B** is the
  better TCP transport (proper reassembly, no userspace crypto if the portal
  does not require it).
- The pragmatic production shape is **B + A**, which is what OMR is: MPTCP for
  TCP, mud/glorytun for UDP/ICMP. On the Mango, B's custom kernel is the
  blocker, leaving A as the only single-stack design.

Recommendation, PoC plan and kill criterion:
[mango-multipath-tunnel](../syntheses/mango-multipath-tunnel.md).
