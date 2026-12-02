---
title: Nebula official docs — config reference & guides (Defined Networking)
url: https://nebula.defined.net/docs/config/ + /docs/guides/
kind: primary
accessed: 2026-10-17
---
status: current (researched 2026-10-17)

# Nebula docs (nebula.defined.net) — config reference & guides

Official config reference of the upstream project (Defined Networking is
Nebula's company; docs cover the slackhq/nebula daemon).

## static_host_map (config/static-host-map)
- Maps a peer's **Nebula IP → one or more routable IPs/DNS names**; entries
  are dialed directly, **no lighthouse mediation** — this is the *bootstrap
  path*: works before and without any lighthouse.
- Every host must have an entry for each lighthouse (discovery itself cannot
  be discovered dynamically); other stable hosts may optionally be listed.
- Multiple addresses are tried in turn until a handshake succeeds. Mixing
  IPv4, DNS names, and bracketed IPv6 literals is allowed.
- Stale entries "waste handshake attempts dialing them" (guides/host-discovery).
- `static_map` stanza controls DNS re-resolution: `cadence` (default 30s),
  `lookup_timeout` (250ms), `network` (**default `ip4`** — the repo must and
  does set `network: ip` for IPv6 endpoints).

## lighthouse & DNS (config/lighthouse, guides/using-lighthouse-dns)
- `am_lighthouse: true` only on lighthouses; members list lighthouses'
  **Nebula IPs** under `lighthouse.hosts` (empty on lighthouses).
- Lighthouse learns a host's addresses only while it handshakes with it; DNS
  answers only cover hosts seen since last start (plus itself since v1.11.0).
- **Duplicate cert names**: "will result in non-stable answers from the DNS
  server" — the lighthouse returns the Nebula IP of whichever host it most
  recently handshook with. Root cause: a node's IP address is the only
  identifier that MUST be globally unique, not the cert name.

## relay (config/relay)
- Introduced v1.6.0. Relay hosts forward between peers with hard NATs.
- `am_relay: true` to forward; `use_relays: true` (default) to use them;
  hosts list candidate relays under `relay.relays` (Nebula IPs), which the
  lighthouse advertises back during handshakes. "You cannot relay to a
  relay." Any host can relay; should sit behind a public IP + open UDP.

## firewall (config/firewall)
- Default **deny all** in both directions; only allow rules exist.
- Rule fields: `port` (any/number/range), `proto` (any/tcp/udp/icmp), `cidr`
  (remote), `local_cidr` (destination filter for unsafe_routes), and identity
  selectors `host` / `group` / `groups` / `ca_name` / `ca_sha`.
- Since v1.9.0: `port AND proto AND (ca_sha OR ca_name) AND (host OR group OR
  groups OR cidr) AND local_cidr`.
- `outbound_action`/`inbound_action`: drop (default) or reject.
- `punchy.punch/respond` keep NAT mappings alive; `respond: true` makes a
  host reply to inbound punches to re-open mappings both sides.

## Host discovery (guides/host-discovery)
Two paths: (1) static — entry in the peer's own static_host_map; (2) dynamic
— ask a lighthouse, which remembers "where every host was last reachable".
Handshake-report addresses come from local interfaces (filtered) plus
`lighthouse.advertise_addrs`.
