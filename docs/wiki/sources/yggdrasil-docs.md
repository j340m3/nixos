---
title: Yggdrasil Network — docs, admin API, releases (yggdrasil-network.github.io)
url: https://yggdrasil-network.github.io/ + docs/admin.html, configurationref.html, about.html + github.com/yggdrasil-network/yggdrasil-go/releases
kind: primary
accessed: 2026-10-17
---
status: current (researched 2026-10-17)

# Yggdrasil — official docs digest

## Status (2026-10-17)
- **Alpha-level research project**, actively maintained. Latest release
  **v0.5.14 (2026-06-19)** — no v0.6 yet; v0.5.13 (2026-02-24) improved
  routing (minimize cost + tree distance), v0.5.14 added `GroupPassword`
  (closed overlays on a shared password), packet queues capped at 1 MB.
- Key-derived addressing: each node has a location-independent cryptographic
  identity (Ed25519 box keys); **stable IPv6 addresses are generated from the
  key**, live in `200::/7`, and move with the node. No central authority; no
  exit nodes.
- Warning from docs: alpha — "it may be dangerous to rely solely on Yggdrasil
  for any life-or-death workloads."

## Identity & persistence
- `PrivateKey` (or `PrivateKeyPath`) in config; if unset, random per start.
  To keep identity, persist keys (NixOS module: `persistentKeys = true`).
- Admin socket (localhost:9001 or unix socket; `yggdrasilctl` CLI):
  `getSelf` → `key` (hex EncryptionPublicKey), `coords`, subnet info,
  `build_version`. This is the harvesting command for a bootstrap roster.
- Node info & DHT via `getDHT`/`getPeers`/`getNodeinfo`.

## Peering & pinning (configurationref.html)
- `Peers`: tls/tcp peering URIs (e.g. `tls://host:1337`); peer URIs accept
  `key=PUBLICKEY` to pin a *per-peer* identity and `maxbackoff=DURATION`.
- `AllowedPublicKeys`: **whitelist of box pubkeys allowed to peer with this
  node**; when populated, only those nodes can peer. Explicitly *not* a
  traffic firewall ("does not control who can send you traffic … need an
  IPv6 firewall").
- `Listen`: inbound listener URIs (e.g. `tcp://0.0.0.0:1337`).
- `IfName`/`IfMTU` control the TUN interface; multicastPeerings for LAN
  discovery.
- Bridging warning: connecting a private overlay node to a *public* peer
  bridges the two networks — pin with AllowedPublicKeys to stay closed.
