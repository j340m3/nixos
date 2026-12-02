# MT7628 / GL-MT300N-V2 measured throughput

Collected 2026-12-02. All figures are for the 580 MHz single-core MT7628 with
no crypto acceleration; the CPU is the bottleneck, not the 100 Mbit ports.

## WireGuard

| source | setup | result |
|---|---|---|
| [cyyself/wg-bench](https://github.com/cyyself/wg-bench) | GL-iNet MT300N V2 / MT7628AN, OpenWrt 23.05.5, 5.15.167, netns + iperf3 | **19.4 Mbit/s** |
| same README | Buffalo WCR-1166DS / MT7628AN | 18.3 Mbit/s |
| same README | GL-iNet MT300N V1 / MT7620N | 19.2 Mbit/s |
| [schroederdennis.de](https://schroederdennis.de/allgemein/gl-inet-mango-gl-mt300n-v2-wireguard-performance-config) | two Mangos, site-to-site WG over RJ45, iperf3 | TCP 1 stream 31.8, 4 streams 34.9; UDP 1 stream 26.4, 4 streams 21.3; TCP HTTP download 33.2 Mbit/s |
| [ffmuc Gluon speed tests](https://ffmuc.net/wiki/knb:gluon.speed-with-wg) | GL.iNet MT300N v2, LAN, WG+VXLAN+BATMAN_V, v2020.x | 25 / 22 Mbit/s (ookla) |
| [OpenWrt techdata](https://openwrt.org/toh/hwdata/gl.inet/gl.inet_gl-mt300n_v2) | vendor-style figure | WireGuard 45, OpenVPN 11 |

Interpretation: **~20–35 Mbit/s** WireGuard is the realistic band; the 45 Mbit/s
vendor figure is not reproduced by independent tests. wg-bench is a pure
CPU/stack index (one device, both tunnel ends) — the forum thread itself warns
the absolute numbers do not transfer to a real WAN path.

## Plain routing / NAT

No separate NAT benchmark was found for this exact board. Bounds that do apply:

- Both Ethernet ports are 100 Mbit (techdata), so any wired path is capped at
  ~94 Mbit/s TCP regardless of CPU.
- MT7628 has no hardware NAT engine; OpenWrt's `kmod-nft-offload` is netfilter
  *software* flowtable acceleration and does not offload WireGuard (UDP) or
  tunnelled traffic. So NAT itself is cheap; the CPU cost is encryption and the
  radio.
- Gluon figures (WG+VXLAN+BATMAN overhead) at 25/22 Mbit/s imply the
  encrypted-and-tunnelled path, not raw NAT, is the binding constraint.

## STA + AP on one radio

- travelmate README: sharing one radio "works, but costs a noticeable amount of
  throughput" (see [travelmate](travelmate.md)).
- Field report on the same SoC: "AP (travel network) + STA (upstream hotel
  WiFi)" is the working configuration on 25.12.4, no separate figure given
  ([openwrt-mr3020-travel-router-fieldreport](openwrt-mr3020-travel-router-fieldreport.md)).
- MT7603 `iw list` (single 2.4 GHz radio, 2x2:2): interface combinations are
  `#{managed, AP, mesh point, P2P-client, P2P-GO} <= 4`, `total <= 4`,
  `#channels <= 1`, and STA/AP beacon intervals must match. So AP+STA is legal
  but both must sit on the **same channel**, and a scan takes the radio away
  from the AP (clients see a hiccup).

> CONTRADICTION: no source gives a number for the AP+STA throughput penalty.
> The qualitative claim ("noticeable") is all that is documented; do not
> invent a percentage.

## Why it matters

A 2.4 GHz 2x2:2 802.11n radio tops out around 100–130 Mbit/s of real UDP/TCP
throughput even in AP-only mode on this class of hardware, so the radio, the
100 Mbit switch and the CPU all land in the same 20–100 Mbit/s band. Any
encrypted overlay (WireGuard) costs roughly two thirds of the CPU budget at
20 Mbit/s, which is why "MPTCP over two uplinks" cannot exceed the single-link
ceiling on this box.
