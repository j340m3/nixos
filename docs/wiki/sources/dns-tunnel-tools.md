# DNS tunnel tools: iodine, dnscat2, dns2tcp

Primary READMEs fetched 2026-12-02:

- iodine — <https://github.com/yarrick/iodine> (README.md)
- dnscat2 — <https://github.com/iagox86/dnscat2> (README.md)
- dns2tcp — <https://github.com/alex-sector/dns2tcp> (README)

These are vendor/author statements unless marked as measurement. Only iodine
publishes a performance table.

## iodine — IPv4 over DNS

- Server needs: control of a real domain, an NS delegation for a subdomain, a
  public IP, and `iodined`. Client needs the domain (and optionally the relay
  resolver). Server and client "are required to speak the exact same protocol";
  in practice, the same version.
- The client uses the system resolver by default; if UDP/53 to arbitrary hosts
  is allowed, iodine "will detect this, and switch to raw UDP tunneling"
  (i.e. it stops looking like DNS). `-r` forces DNS mode.
- Upstream data is gzipped then encoded Base32 / Base64 / Base64u / Base128
  (auto-detected). DNS limits: one query per packet, query ≤256 chars, each
  label ≤63 chars; therefore short subdomains matter.
- Request types: `NULL` and `PRIVATE` (type 65399) give the most downstream
  bandwidth, then `TXT`, `SRV`, `MX`, `CNAME`, `A`. `-T` forces a type; `-M`
  caps hostname length (minimum ~100, because 1200-byte packets split into at
  most 16 fragments); `-m` sets fragment size.
- **Lazy mode**: the server withholds an answer until the next query arrives, so
  it always has a query to answer. This improves interactive latency and lets
  pings drop to a 4 s interval. Impatient resolvers return SERVFAIL; data still
  gets through, but logs fill.
- Timeouts: server rejects clients idle >60 s; client exits after 60 s without
  downstream data.
- Security: "the tunneled data traffic is not encrypted at all"; the README
  recommends a VPN or SSH over it.

### Measured performance (author's table, protocol 00000502, lazy mode,
`iodine -M255`, `iodined -m1130`)

| Path | Downstream fragment | Upstream kbit/s | Downstream kbit/s | Ping up (ms) | Ping down (ms) |
|---|---|---|---|---|---|
| Laptop → Wi-Fi AP :53 | 982 | 43.6 | 131.0 | 28.0 ± 4.6 | 26.8 ± 3.4 |
| Laptop → home server :53 | 1174 | 48.0 | 305.8 | 26.6 ± 5.0 | 26.9 ± 8.4 |
| Laptop → DSL provider :53 | 1174 | 56.7 | 367.0 | 20.6 ± 3.1 | 21.2 ± 4.4 |
| … `-Ttxt -Obase128` | 1018 | 56.7 | 174.7 | — | — |
| … `-Tcname -Obase32` | 151 | 56.7 | 43.6 | — | — |
| wired, no Wi-Fi | 1174 | 74.2 | 585.4 | 20.2 ± 5.6 | 19.6 ± 3.4 |
| Wi-Fi + OpenVPN (LAN path) | 1186 | 166.0 | 1022.3 | 6.3 ± 1.3 | 6.6 ± 1.6 |
| wired (LAN path) | 1186 | 677.2 | 2464.1 | 1.3 ± 0.2 | 1.3 ± 0.1 |

The author's explanation: "iodine requires confirmation for every data
fragment before moving on to the next", so throughput scales with DNS
responsiveness, not with raw link bandwidth. This is why a 20 ms path yields
tens of kbit/s, and a 1 ms path yields Mbit/s.

### Delegation and name length (README + `iodined(8)`, re-fetched 2026-12-02)

- "We use a short name for the subdomain, to keep as much space as possible
  available for the data traffic." The NS target "must be a name (not an IP
  address), and that name itself must have an `A` record (not a `CNAME`)."
- `-M namelen`: maximum upstream hostname length, **default 255**, usable range
  about 100–255. Lowering it trades upstream bandwidth for downstream
  bandwidth and stabilises flaky relays.
- The man page calls the topdomain "normally a subdomain to a domain you own"
  and says "Use a short domain name to get better throughput"; it does not
  forbid the apex. Delegating the apex at the registrar is the same NS
  mechanism applied at the zone root.
- `-c` (server) **disables the client-IP check** for DNS server clusters; it is
  not compression. It widens replay/injection exposure and is called out in the
  SECURITY section.
- Coexistence: `-l listen_ip`, `-p port` (serve on non-53), `-b dnsport`
  (forward non-tunnel queries to a real resolver; "not fully transparent").
- `-n auto|external_ip` controls the address returned in NS responses (useful
  behind NAT). `-i max_idle_time` supports on-demand activation.
- Security: login is challenge-response MD5, but all other data is "NOT
  encrypted"; the man page recommends SSH/VPN inside the tunnel and a firewall
  on the tun interface that allows only the SSH/VPN port.

## dnscat2 — encrypted C&C over DNS

- Explicitly **not** a general-purpose "get off a hotel network" tool: "This
  isn't designed to get you off a hotel network, or to get free Internet on a
  plane." It is a C&C channel that can also tunnel TCP via `listen`.
- Client C, server Ruby. Works through the DNS hierarchy with an authoritative
  domain, or "direct" to UDP/53. Direct mode is "faster" but "much more obvious
  in a packet log (all domains are prefixed with `dnscat.`) … will frequently be
  blocked by firewalls".
- Encrypted by default: ECDH key exchange, Salsa20, SHA3; the author states the
  scheme is self-designed and "hasn't been professionally audited". Pre-shared
  `--secret` or a short authentication string provides MITM protection.
- No throughput figures are published in the README (unmeasured here). Its
  polling/ack design and Ruby server make it a poor choice for bulk traffic;
  treat it as an interactive/control channel, not a browsing transport.

## dns2tcp — TCP relay over DNS

- Relays TCP connections over DNS; server exposes a named resource list
  (`ssh`, `smtp`, `pop3`, arbitrary host:port) and a chroot.
- "There is only a simple identification mecanism but no encryption"; the
  README itself calls DNS encapsulation "an unsecure and anonymous transport
  layer" and recommends public external services.
- Known bug: "DNS desynchronisation"; server not supported on Windows.
- No performance data published (unmeasured). The design (one key, no
  encryption, old codebase) makes it a last-resort compatibility tool.

## Cross-tool requirements and limits

| Requirement | iodine | dnscat2 | dns2tcp |
|---|---|---|---|
| Authoritative domain + NS delegation | yes | yes (or direct UDP/53) | yes |
| Server public IP | yes | yes | yes |
| Encryption | none | yes (unaudited) | none |
| Client privilege | tun device | none for DNS mode | none for DNS mode |
| Bulk throughput | ~0.04–0.6 Mbit/s typical, up to ~2.5 Mbit/s on LAN | low/unpublished | low/unpublished |
| Detectability | high query volume, long labels, NULL/TXT; raw-UDP fallback is obvious | high (`dnscat.` prefix in direct mode) | high |

All three depend on recursive DNS egress from the client to the authoritative
server. A portal that only permits its own resolver still usually forwards
recursive queries — that is the entire premise — but a resolver that blocks
long labels, NULL/TXT, or non-standard types breaks the tunnel
(the iodine README above documents exactly these failure modes).
