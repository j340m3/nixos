# Tunnel transports: requirements, throughput, MTU, detectability

Compiled 2026-12-02. Facts come from the tool documentation in
[DNS tunnel tools](../sources/dns-tunnel-tools.md) and
[ICMP/TCP/QUIC/UDP tunnels](../sources/icmp-udp-tcp-tunnels.md); the numbers are
the authors' measurements where stated and marked unmeasured otherwise.

## First decide: login or bootstrap?

These are different jobs and must not be mixed silently.

- **Login** is the intended path: authenticate to the portal, then run a normal
  VPN ([auth flows](captive-portal-auth-flows.md)).
- **Bootstrap** is a transport that works *before* authentication, to reach a
  server when the portal is unusable or the network is deliberately restricted.
  It is slower, more fragile, and legally riskier. It should require explicit
  user opt-in.

## Inventory

| Transport | Path requirement | Server requirement | Throughput (evidence) | Added latency | MTU / overhead | Detectability |
|---|---|---|---|---|---|---|
| DNS (iodine) | recursive DNS egress; UDP/53 to resolver | domain + NS delegation + public IP | 43–677 kbit/s up, 131 kbit/s–2.46 Mbit/s down (measured, author) | ~20–28 ms RTT on WAN paths; one fragment in flight | 1174 B downstream fragment at `-m1130`; DNS query ≤256 B, label ≤63 B | high: long labels, NULL/TXT, query volume; raw-UDP fallback obvious |
| DNS (dnscat2) | same, or direct UDP/53 | authoritative DNS or UDP/53 listener | unpublished (low; polling design) | high | DNS limits as above | high in direct mode (`dnscat.` prefix); encrypted payload |
| DNS (dns2tcp) | same | authoritative DNS, resource allowlist | unpublished (low) | high | DNS limits | high; no encryption, known desync bug |
| ICMP (ptunnel-ng) | ICMP echo permitted end-to-end | root/raw socket proxy | unpublished | low–medium | IP+ICMP 28 B + ptunnel header | high: ICMP payload size/rate; default magic is signatured |
| HTTP CONNECT | proxy allows CONNECT to target:port | HTTP proxy | proxy-dependent | one RTT setup | TCP inside; no extra encapsulation | low–medium: looks like HTTPS to one host |
| WebSocket/H2 (wstunnel) | TCP 80/443 egress, TLS not intercepted | VPS + cert; `--restrict-to` | vendor claims Gbit/s on a single connection (unverified) | one TLS RTT + upgrade | TCP+TLS+WS framing; WG inside needs MTU 1400, 1300 if lossy | low: valid TLS to a real host; self-signed/shared cert is fingerprintable |
| QUIC/WebTransport (wstunnel `wts://`) | UDP 443 end-to-end | VPS + TLS 1.3 + UDP port | unpublished | 0-RTT possible after first | QUIC+HTTP/3 overhead; needs path MTU | medium: UDP 443; blocked wherever all UDP is blocked |
| SSH `-D` | TCP/22 (or alt port) to sshd | sshd account | high (crypto-bound) | low | TCP inside SSH | medium: SSH banner/port; DPI can block |
| udp2raw | any IP protocol it can spoof (TCP/UDP/ICMP) | root on both ends + iptables rule | unpublished (author shows iperf3 graphs only) | low | fake TCP 40–60 B; ICMP 28 B | medium–high: fake handshake/seq anomalies; README admits ISPs can distinguish "though costly" |
| WireGuard | UDP port egress | WG peer | high | low | 60 B (IP+UDP+WG) → 1440 payload on 1500 | high: fixed handshake sizes, known header |
| AmneziaWG | UDP port egress | AWG peer with matching params | vendor claims "high performance" | low | + junk/padding; keep `Jmax`/padding under MTU | low–medium: obfuscated handshake, but junk bursts are themselves a pattern |
| glorytun / OMR | UDP (or TCP for glorytun TCP) | VPS + glorytun; OMR server | multipath aggregate; no public benchmark | low; >500 ms links discouraged | PMTU discovery without ICMP; picks minimum on asymmetric paths | medium: UDP flow, AEAD; OMR's Shadowsocks TCP path is more fingerprintable |

## What each transport tells you about the path

- DNS works but nothing else → DNS tunnel is the only option; expect
  tens of kbit/s and high latency, not browsing.
- TCP 443 works but UDP does not → WebSocket/TLS tunnel; QUIC, WireGuard and
  glorytun are out.
- ICMP works but TCP is filtered → ptunnel-ng; rare on hotel networks.
- Only a proxy is reachable → HTTP CONNECT; it will usually allow only 443.
- Nothing works except the portal → do not tunnel; complete the portal login or
  hand off.

## Throughput and latency model

iodine is the only tool here with published measurements. The author's
explanation is the model for all request/response tunnels: "iodine requires
confirmation for every data fragment before moving on to the next", so
throughput ≈ fragment size / RTT, and latency is dominated by the number of
round trips, not by link bandwidth
([iodine table](../sources/dns-tunnel-tools.md)).

- 1174 B / ~27 ms ≈ 43 kB/s ≈ 350 kbit/s theoretical; measured downstream was
  131–367 kbit/s depending on path and encoding.
- On a 1 ms LAN path the same tool reached 2.46 Mbit/s down / 677 kbit/s up.
- Encoding matters: `CNAME` + Base32 dropped the downstream fragment to 151 B
  and throughput to 43.6 kbit/s. `TXT` with Base128 was ~1 kbit/s short of
  `NULL`.
- Lazy mode (server answers the previous query) is what makes interactive use
  tolerable; impatient resolvers return SERVFAIL but data still flows.

For TCP-in-TCP transports (SSH, WebSocket, HTTP CONNECT), the classic
TCP-over-TCP meltdown applies on lossy paths; udp2raw exists specifically to
avoid it by keeping UDP semantics under a fake TCP header
([udp2raw](../sources/icmp-udp-tcp-tunnels.md)).

## MTU budget

On a 1500-byte IPv4 path ([derived table](../sources/icmp-udp-tcp-tunnels.md)):

- IP+UDP leaves 1472; WireGuard's 32-byte transport header leaves 1440.
- WireGuard inside TLS/WebSocket needs explicit MTU reduction: wstunnel
  recommends 1400, and ~1300 when throughput suffers.
- Fake TCP (udp2raw) adds 20 B TCP plus MSS/SACK/TS/wscale options (40–60 B
  total); ICMP adds 8 B plus ptunnel's own header.
- DNS is not MTU-bound but message-bound: 256-byte queries, 63-byte labels,
  1200-byte iodine packets split into at most 16 fragments.
- AmneziaWG warns that junk/padding above the system MTU causes kernel
  fragmentation, "which looks suspicious from the censor side".

Practical rule: set the inner MTU from the *measured* path, not from 1500; a
tunnel that works but fragments will look broken and suspicious at the same
time.

## Detection and blocking behaviour

Evidence is mixed; treat this as a risk model, not a measurement.

- **Volume/shape heuristics** are the obvious DNS detector: long unique labels,
  high query rate to one zone, NULL/TXT-heavy traffic, and responses much larger
  than queries. iodine's own README documents the shape it produces; dnscat2's
  author says direct mode is "much more obvious in a packet log".
- **Protocol fingerprints**: WireGuard's fixed handshake sizes are the canonical
  example; AmneziaWG's whole design is an admission that the base protocol is
  identifiable. udp2raw's fake TCP is distinguishable by seq/handshake
  anomalies, by the author's own admission.
- **Port/protocol mismatch**: TCP/53 or UDP/443 carrying non-DNS/non-QUIC
  traffic is easy to flag; so is ICMP with large, regular payloads.
- **TLS fingerprints**: a self-signed or shared certificate (wstunnel's
  embedded cert) is a stronger signal than the traffic pattern. Use a real
  certificate and a plausible SNI if this path is used at all.
- **Policy blocks**: many portals block all UDP (kills QUIC/WG/glorytun), drop
  ICMP (kills ptunnel), allow only the portal's resolver (DNS tunnels may still
  work if recursion is permitted), or allow only 80/443 (kills SSH and DNS).
- **Active probing**: censors can connect to a suspected endpoint and see what
  it speaks. AmneziaWG's "disable cookies" option exists precisely because
  cookie replies are a fingerprint.

No claim here is backed by a controlled measurement on a hotel network. The
safe engineering assumption is that a determined operator can detect all of
these; the goal is to avoid accidental detection by broken clients, not to
guarantee invisibility.

## Legal, ethical and automation policy

This is project policy, not legal advice.

- **Portal login is authorised use.** Replaying a click-through, terms, voucher
  or user-supplied credential to the portal the network presents is what the
  network asks for. Automating it is reasonable, with the user's credentials and
  consent.
- **Bypassing payment, quota or a ban is not.** DNS/ICMP/VPN tunnels used to get
  free access, MAC spoofing to reset a quota, and voucher guessing are theft of
  service or fraud in many jurisdictions, and violate the network's terms. The
  engine should refuse these.
- **Never harvest or replay third-party credentials.** Only the user's own
  account, stored in sops, scoped to that portal.
- **Do not weaken TLS.** No global `--insecure`, no installing portal CAs, no
  intercepting client traffic. RFC 8910's security section makes the same point
  from the network side: portals should not force users to disable DNSSEC/VPN.
- **Prefer the intended path.** Authenticate, then run WireGuard. Tunnels are a
  fallback for broken portals and restricted networks, and should be opt-in,
  logged, and easy to disable.
- **Respect the venue.** Captive portals are often the venue's only control over
  its own network. High-volume tunnelling can degrade service for others and get
  the device blocked; rate-limit and stop on repeated failures.
- **Safe to automate**: detection, CAPPORT, click-through/terms, voucher entry,
  stored-credential login, session extension, post-auth verification, handoff.
- **Not safe to automate**: payment, captcha, MFA/SSO, account creation,
  credential stuffing, MAC spoofing, quota evasion, and any tunnel whose purpose
  is to avoid paying.

## Recommended order for the Mango

1. Detect ([detection](captive-portal-detection.md)); if a portal exists, try
   the intended login flow, then hand off for JS/captcha/SSO.
2. After login, verify and bring up WireGuard (normal, fast, encrypted).
3. If the portal is broken but TCP 443 egress works: wstunnel to a controlled
   VPS, then WireGuard inside it.
4. If only SSH is reachable: `ssh -D` SOCKS, for interactive use only.
5. If only DNS works: iodine, opt-in, expect tens of kbit/s; never present it as
   "internet".
6. ICMP/udp2raw/QUIC variants only when the port matrix proves the path and the
   user has opted in.

This ordering matches the existing captive-portal research
([circumvention](../concepts/captive-portal-circumvention.md),
[comparison](../syntheses/captive-portal-bypass-comparison.md)) but adds the
measured performance, MTU and detection constraints above.
