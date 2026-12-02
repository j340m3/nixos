# ICMP, TCP, WebSocket, QUIC and UDP tunnels (tool facts)

Primary documentation fetched 2026-12-02. Vendor claims are marked; header
arithmetic is derived, not quoted.

Sources:

- ptunnel-ng — <https://github.com/utoni/ptunnel-ng> (README)
- udp2raw — <https://github.com/wangyu-/udp2raw> (README)
- wstunnel — <https://github.com/erebe/wstunnel> (README)
- AmneziaWG (Go implementation) — <https://github.com/amnezia-vpn/amneziawg-go>
  (README)
- glorytun — <https://github.com/angt/glorytun> (README)
- OpenMPTCProuter — <https://github.com/Ysurac/openmptcprouter> (README +
  wiki "Technologies")
- HTTP CONNECT — RFC 9110 §9.3.6, <https://www.rfc-editor.org/rfc/rfc9110.txt>
- OpenSSH `ssh(1)` — <https://man.openbsd.org/ssh.1>

## ICMP: ptunnel-ng

- Tunnels TCP through ICMP echo request/reply. Both ends need raw sockets
  (root, or `-u` to drop privileges after start).
- Client listens locally and forwards to a fixed destination through the proxy:
  `ptunnel-ng -p proxy -l 2222 -r host -R 22`, then `ssh -p 2222 localhost`.
- Server can restrict destinations (`-r`/`-R`), which is the safe deployment
  pattern: the tunnel can only reach the SSH daemon, not the whole internet.
- Password auth (`-P`) is supported; the README warns it is visible in `ps`.
- `-m` changes the "magic value" because "an IDS/IPS or Firewall might try to
  fool you" — an explicit admission that the default signature is known.
- Operational test: if `ping proxy` works, the path probably permits the
  tunnel; if ping works but the tunnel does not, change the magic value.
- No throughput figures published (unmeasured).

## Raw UDP wrappers: udp2raw

- Turns UDP into **fake TCP**, plain UDP, or ICMP using raw sockets. Designed
  to bypass UDP blocking/QoS and to avoid TCP-over-TCP meltdown.
- Fake TCP mode simulates the 3-way handshake, `seq`/`ack`, and the MSS, SACK,
  timestamp and window-scale options; it does **not** implement congestion
  control or retransmission, so it keeps UDP semantics.
- Crypto: AES-128-CBC and HMAC-SHA1 when configured (defaults are aes128cbc +
  md5; weaker `xor`/`simple` exist for routers); anti-replay window; heartbeats;
  on timeout the client changes
  source port and reconnects, recovering existing UDP conversations.
- Requires root and an iptables rule to stop the kernel from RST-ing the fake
  TCP flow (`-a` adds it, `-g` prints it). `--lower-level` can send at L2 to
  bypass local iptables.
- The README concedes: "ISPs may be able to distinguish the simulated tcp
  traffic from the real TCP traffic (though it's costly)"; `--seq-mode` tunes
  the seq behaviour to make that harder.
- No MTU default documented; fake TCP adds 20 B IP + 20 B TCP + options
  (MSS/SACK/TS/wscale), so budget ≥40–60 B per packet and lower the inner MTU
  accordingly (derived).

## WebSocket / HTTP/2 / QUIC: wstunnel

- Tunnels arbitrary TCP/UDP/Unix/stdio through WebSocket (`ws`/`wss`), HTTP/2
  (`http`/`https`), or WebTransport (`wts://`, HTTP/3 over QUIC).
- Client can expose SOCKS5, HTTP proxy, transparent proxy (`tproxy+tcp/udp`,
  Linux, CAP_NET_ADMIN), or static/reverse port forwards.
- Server controls: `--restrict-to host:port`, a secret HTTP upgrade path
  prefix, mTLS, certificate auto-reload. These are the pieces needed to avoid
  running an open relay.
- HTTP/2 caveat: reverse proxies/CDNs buffer the request, and nginx downgrades
  to HTTP/1.1, which cannot stream — HTTP/2 "only works with the server directly
  exposed".
- WebTransport caveat: UDP must be reachable end-to-end; TLS 1.3 is mandatory;
  an HTTP CONNECT proxy cannot carry it (CONNECT tunnels TCP only). This makes
  QUIC useless on the many portals that block all UDP.
- MTU guidance: for WireGuard inside wstunnel use MTU 1400, and lower to ~1300
  on throughput problems to avoid fragmentation.
- Stealth guidance from the author: use a real certificate (the embedded one is
  self-signed and shared by every wstunnel user), a custom upgrade path, and a
  believable SNI. Performance claim: Rust rewrite can "saturate a gigabit
  ethernet card with a single connection" (vendor claim; benchmark is an image,
  no numbers in text).

## WireGuard with DPI evasion: AmneziaWG

- WireGuard-Go fork that keeps WG's crypto/architecture and adds obfuscation:
  junk packets before the handshake (`Jc`, `Jmin`, `Jmax`), padding of handshake
  and transport messages (`S1`–`S4`), header type ranges (`H1`–`H4`), custom
  signature packets (`I1`–`I5`), random trailers (AWG 3.1+), optional header
  protection, and disabling cookie replies to resist active probing.
- Most parameters are "server-side" (must match) or "client-side"; junk and
  signature packets carry no data and are normally client-only.
- MTU warning: if `Jmax` or a padded packet exceeds the system MTU, the kernel
  fragments it, "which looks suspicious from the censor side". Keep padding
  under the path MTU.
- Performance: vendor claim "maintains high performance"; the added bytes are
  small but handshake junk/padding increases first-packet size and cost.

## Multipath UDP: glorytun and OMR

- glorytun: "small, simple and secure multipath UDP tunnel". AEAD with
  AEGIS-256 when AES-NI is present, otherwise ChaCha20-Poly1305; ECDH
  Curve25519; hourly key rotation; replay/timestamp protection with a 10-minute
  clock window.
- Multipath aggregation and failover; links above ~500 ms latency are "not
  recommended"; traffic shaping is manual.
- Path-MTU discovery "without ICMP": it guesses MTU rather than relying on
  next-hop MTU/ICMP, specifically to avoid ICMP black holes; in asymmetric
  paths it picks the minimum.
- OpenMPTCProuter defaults (wiki "Technologies"): **Shadowsocks-libev for TCP**
  and **glorytun TCP for UDP/ICMP**, both over MPTCP. Alternatives: V2Ray,
  glorytun UDP (aggregation without MPTCP), MLVPN, OpenVPN TCP (slower).
- "Shadow" in OMR documentation therefore means the Shadowsocks TCP proxy
  path, not a separate protocol.

## SSH and HTTP CONNECT

- `ssh -D [bind:]port` opens a local SOCKS4/SOCKS5 proxy; it forwards **TCP
  only**. It is encrypted and needs a reachable sshd. Because SSH itself runs
  over TCP, nesting it inside another lossy TCP tunnel reintroduces
  TCP-over-TCP; udp2raw's README links the canonical explanation of that
  problem.
- HTTP `CONNECT` (RFC 9110 §9.3.6) asks a proxy to "establish a tunnel to the
  destination origin server … thereafter restrict its behavior to blind
  forwarding of data". There is no default port; the client must send
  `host:port`. Most proxies allow only 443 (and sometimes 80), which is why
  CONNECT is a good fit for TLS-wrapped tunnels and a bad fit for arbitrary
  ports.

## Derived header budget (IPv4, 1500-byte path)

| Layer | Bytes | Payload left |
|---|---|---|
| Ethernet/PPP path MTU | — | 1500 |
| IP + UDP | 28 | 1472 |
| WireGuard transport | 32 | 1440 |
| WG inside wstunnel/TLS/TCP | 20 TCP + TLS record/framing | ~1300–1400 recommended |
| IP + ICMP (ptunnel) | 28 + ptunnel header | ~1450 minus header |
| IP + TCP + options (udp2raw fake TCP) | 40–60 | ~1440–1460 |

These are arithmetic, not measurements; real paths may be lower (PPPoE 1492,
mobile 1400–1500).
