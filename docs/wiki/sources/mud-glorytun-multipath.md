# mud / glorytun: userspace multipath UDP tunnel

Primary sources read 2026-12-02:

- glorytun — <https://github.com/angt/glorytun> (README on `master`; wiki Home;
  repo HEAD `32267e86`, last commit **2020-10-30**, last push 2022-02-02).
- mud — <https://github.com/angt/mud> (the protocol implementation glorytun
  wraps; HEAD `10f9ba1a`, 2026-11-08; `mud.c`, `mud.h` read directly).
- OMR packaging — <https://github.com/Ysurac/openmptcprouter> wiki
  "Technologies" and the feeds repo user manual (`a09d5390`, 2026-11-30).

Code facts carry `mud.c` line numbers from that HEAD. Statements from the
READMEs are author claims, not measurements.

## What the protocol is

- glorytun README: "a small, simple and secure multipath UDP tunnel"; only
  dependency is libsodium ≥ 1.0.4.
- Crypto: **AEGIS-256 when AES-NI is available, otherwise ChaCha20-Poly1305**
  (auto-negotiated between peers); ECDH over Curve25519; keys rotated hourly;
  every message timestamped, 10-minute clock window accepted by default.
- Multipath claim: "allows a TCP connection (and all other protocols) to
  explore and exploit all available links without being disconnected";
  aggregation "should work on all conventional links", but "only very high
  latency (+500 ms) links are not recommended for now". Backup paths exist and
  "will be used only in case of emergency".
- Path MTU is **guessed**, not learned from ICMP ("to avoid ICMP black holes");
  on asymmetric paths the minimum MTU wins.
- Traffic shaping is manual and is described as an input to the scheduler.

## Scheduler and path state (mud.c)

`struct mud_path` (mud.c:78-116) carries `rtt`, `rtt_last`, `loss`, `probe`,
MTU state, per-path rate and a peer identity. Path status is one of
`MUD_DEAD`, `MUD_PROBING`, `MUD_LOSSY`, `MUD_BACKUP`, `MUD_DEGRADED`,
`MUD_READY`.

- **Selection is weighted random, not per-packet round robin**
  (`mud_select_path`, mud.c:455-475): a random 64-bit value is drawn and
  compared against each `READY` path's `tx.rate` in turn; paths that are not
  `READY` are skipped entirely.
- **Per-path rate is measured, not configured** (`mud_update_rl`,
  mud.c:913-946): when the peer's receive window grows faster than the local
  send window, the rate is set from delivered bytes / time; when forward delay
  is unchanged the rate is increased by 10% per update; user/peer caps
  (`tx_max_rate`, `max_rate`) clamp it.
- **Loss is a packet-count EWMA** over roughly the last 1000 packets
  (mud.c:921-931), scaled to 0-255. A path whose `tx.loss` or `rx.loss`
  exceeds `conf.loss_limit` becomes `MUD_LOSSY` and receives no new traffic
  (mud.c:1226-1229). There is no FEC and no tunnel-level retransmission.
- **Dead detection is time-based**: a path with no message for 2 minutes is
  zeroed (mud.c:1201-1207); keepalive probes are sent when a `READY` path goes
  idle (mud.c:1247-1263).
- **MTU probing** searches between 576/1280 bytes and 1450 bytes plus the mud
  header, by binary search with probe packets (mud.c:949-982). Effective inner
  MTU is therefore below 1450 and must be set on the tun device.

### No ordering layer — derived

A grep of `mud.c` for `seq`, `window` and `reorder` returns nothing: mud has no
packet sequence number, no reorder buffer and no retransmission. Packets are
encrypted whole and written to the tun device in arrival order. Aggregating
paths with different RTT therefore reorders **inner** packets, and the inner
TCP is what repairs it (retransmits / smaller cwnd). The README's "without
being disconnected" is a statement about session survival, not about ordering.

This is the main structural difference from MLVPN and MQVPN, which OMR exposes
with explicit reorder buffers (see [openmptcprouter](openmptcprouter.md)):
MLVPN defaults to a 128-packet reorder buffer with 50 loss / 300 ms latency
tolerances; MQVPN offers Reed-Solomon/XOR FEC, a reorder buffer and nine
schedulers (weighted LB, min RTT, backup, RAP, redundant).

## OMR packaging (two variants, confusing names)

- OMR wiki "Technologies": default is **Shadowsocks-libev for TCP** and
  **glorytun for UDP and ICMP**, "both use MPTCP to aggregate links"; V2Ray can
  do TCP and UDP over MPTCP; **glorytun UDP and MLVPN aggregate without
  MPTCP**.
- OMR user manual: "Glorytun TCP" has an **MPTCP toggle** ("lets this tunnel's
  own underlying connection spread across multiple network paths at the TCP
  level") plus a multiqueue option; "Glorytun UDP" has dynamic rate detection,
  a 7-day key-rotation default and a 25 s keepalive.
- So in OMR "glorytun" names two deployed shapes: a UDP tunnel that does its
  own aggregation, and a TCP-shaped variant that rides MPTCP. Upstream glorytun
  only documents a UDP tunnel.

> CONTRADICTION: the upstream glorytun README describes a UDP-only tunnel,
> while OMR's UI documents a "Glorytun TCP" whose underlying connection is TCP
> and can itself be MPTCP. The OMR variant is a packaged/patched build; upstream
> docs do not describe it. Treat "glorytun" as a family, not one binary.

## Maintenance status

- glorytun itself is dormant: last commit 2020-10-30 (README/wiki unchanged
  since 2020).
- mud is the live codebase (commit 2026-11-08), and OMR's feeds are active
  (2026-11-30). Anything deployed today is effectively **OMR's fork plus mud**,
  not upstream glorytun.

## Relevance to the Mango question

The design gives exactly the properties a "one logical uplink" needs: IP-layer
carriage (so UDP and WireGuard pass unchanged), per-path RTT/loss/rate,
first-class backup paths, and no kernel patches. Its costs are userspace
per-packet crypto and the absence of a reorder/FEC layer, which is why OMR
pairs it with a second mechanism (MPTCP or a reorder-capable tunnel) for TCP.
