---
title: Yggdrasil as the backup overlay (modules/yggdrasil.nix)
status: current (researched 2026-10-17)
sources: `yggdrasil-docs`, ADR-0005, repo files as cited
---

# Concept: Yggdrasil backup overlay (secondary layer)

## Role in the stack
Chain: `modules/nebula.nix` imports `./remote-builder.nix ./yggdrasil.nix` →
every Nebula member gets Yggdrasil too. The two inline-Nebula hosts
(pricklepants, buzz) import `modules/yggdrasil.nix` directly
(hosts/headless/{buzz,pricklepants}/default.nix). ADR-0005 rationale: Nebula
same-LAN traffic hairpins through a VPS and needs the internet as-is;
Yggdrasil is the evaluation target for mesh-style routing that can route
LAN-to-LAN locally. It's a **decoupled fallback** — if Nebula dies (bad CA,
DNS outage, lighthouse drift), Ygg still carries ssh/build traffic; it's
alpha-grade, so nothing life-critical rides it (`yggdrasil-docs`).

## Addressing & identity
- Key-derived IPv6 in `200::/7`; NixOS `persistentKeys = true` stores the
  node key so address stays stable across reboots (`yggdrasil-docs`).
- `constants.host.<n>.ygg` (address) + `.yggPub` (hex box pubkey) are
  **public facts, not secrets**, harvested per host after first boot via
  `yggdrasilctl getSelf` (returns `key`, coords, subnet — `yggdrasil-docs`
  admin API). comment in constants: "null until harvested; consumers are
  null-guarded".

## Pinning (`AllowedPublicKeys`)
`modules/yggdrasil.nix` builds `fleetKeys = filter non-null (map
host.<h>.yggPub or null all hosts)` and sets `settings."AllowedPublicKeys" =
fleetKeys` — upstream semantic: populated list ⇒ **only listed keys may
peer**, effectively pinning the overlay to rostered hosts and closing it
against public-peer bridging (`yggdrasil-docs`). Nuances:
- Not a traffic firewall — the upstream doc explicitly says it doesn't
  restrict overlay traffic once peered.
- Unharvested hosts (null `yggPub`: today buzz, mrpotatohead, jessie, lenny,
  rex per constants) are silently pinned OUT — they can be rostered for
  nebula yet unreachable over the backup overlay ("ygg harvest (T8) must
  cover them, or AllowedPublicKeys pins them out of the overlay").

## Topology
- `yggPort = 1337` all layers. Lighthouses (pricklepants, buzz, jessie,
  mrpotatohead) get `Listen = ["tcp://0.0.0.0:1337"]` +
  `networking.firewall.allowedTCPPorts = [1337]`; members get inbound fw
  closed and instead dial `tls://<endpoint-host>:1337` derived from each
  peer-lighthouse's nebula endpoints (the `:4242` suffix stripped, one URI
  per endpoint-family, `yggPeers` in the module) — ygg tries them all.
- `IfName = "ygg"`, `IfMTU = 65535`; `openMulticastPort = true` for LAN
  auto-peering.
- Lighthouses' own peer list is `mkIf`-guarded empty (they only accept).

## Cross-layer decision rule
Ygg lighthouses reuse the Nebula endpoint hostnames; if WAN endpoints go
stale both layers suffer from the same staleness. Ygg is the honest
fallback only while Nebula's failure isn't "DNS/endpoint data rot" itself
— the same `constants.lighthouses` anchors both, which is both the
flexibility (one roster) and coupling (one staleness) of the design.

## Ops notes
- Harvest workflow per host: boot → `yggdrasilctl getSelf` → paste
  `ygg`/`yggPub` into constants → `fleetKeys` grows on next deploy of
  *every* host (the pinning list is fleet-consumed).
- 0.5.14 notes: group password feature exists if a tighter closed
  sub-overlay is ever wanted; queue cap 1MB fixes memory-growth pathologies
  (`yggdrasil-docs`).
- Cross-ref: ADR-0008 WireGuard layer is orthogonal (client-VPN, plaintext
  JSON peers, no interplay with this module chain).
