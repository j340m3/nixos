# iodine (IP-over-DNS tunnel)

- Source (official): https://github.com/yarrick/iodine (README, code)
- Project site/docs mirror: https://code.kryo.se/iodine/
- License: BSD-like (per README)
- Protocol: IPv4 over DNS; IPv6 only for nameserver transport, not carried inside tunnel. Multiple request types (NULL/PRIVATE best for downstream), upstream encoded (Base32/64/64u/128).

## Purpose
Tunnels IPv4 traffic through DNS queries/responses; useful when internet is firewalled but DNS (UDP 53) is allowed (e.g. captive portals, restrictive networks). Not encrypted by default — recommend double-tunneling (VPN/SSH) over it.

## How it works (key points)
- Server: `iodined <tunnel-ip> <domain>` on public IP with delegated subdomain NS to it; listens on UDP 53 (or forwards). Can do lazy delayed answers to improve latency/performance.
- Client: `iodine [nameserver] <domain>` uses system DNS or specified relay; autodetects raw UDP vs DNS tunneling; gets tunnel IP near server.
- Delegation: `NS` record pointing subdomain to nameserver host; nameserver must have A/AAAA for the NS name.
- Autoprobes fragment size; supports `-T` to force request type (NULL/PRIVATE/TXT/SRV/MX/CNAME/A), `-O` for downstream codec, `-M` for hostname length constraints.
- Performance depends on DNS responsivity/ping latency (multiple fragments in-flight not supported).

## Captive portal relevance
As long as the captive portal allows unauthenticated recursive DNS (common), iodine can tunnel through DNS even if HTTP/other traffic is blocked until portal auth. After establishing tunnel, route traffic via tunnel or use it as a path to authenticate/proxy.

## Operational notes
- Same protocol version required client/server.
- Can handle multiple clients/domains (wildcard topdomain).
- iptables DNAT can redirect port 53 to alternate port if needed.
- Timeout behavior: server drops clients inactive >60s; client exits if no downstream >60s.
- See README for full details on routing/NAT, testing (`dig`), macOS utun, Windows wintun.
