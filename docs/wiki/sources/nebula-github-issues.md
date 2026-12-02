---
title: slackhq/nebula GitHub issues & source digest — handshake/hostmap conflict behavior
url: https://github.com/slackhq/nebula/issues/731, #1259, discussion #1292, handshake_manager.go / hostmap.go docs
kind: primary
accessed: 2026-10-17
---
status: current (researched 2026-10-17)

# Nebula GitHub digest — what conflicts look like

## Issue #731 — two hosts behind one public IP (2022)
Symptom: interchanging handshakes, log error **"wrong host tried to reply to
handshake: <other-ip>"** followed by **"blocking addresses [...] for
handshakes"**; tunnel only usable via relay. Cause: NAT/forwarded UDP port
delivers stage-1 packets to the wrong of two hosts sharing an endpoint.
Nebula defends itself by *blocking* the wrong source addresses — a
self-inflicted outage until the endpoint is fixed. Closed fixed-from-config
(no port forwarding), not by code change.

## hostmap conflict semantics (handshake_manager.go / pkg.go.dev docs)
`CheckAndComplete` rejects a hostinfo insert with:
- `ErrAlreadySeen` — exact same handshake packet seen before (replay);
- `ErrExistingHostInfo` — an entry for the VPN IP with a *newer* handshake;
- `ErrLocalIndexCollision` — local index already used in main/pending map.
Non-fatal notes: "New host shadows existing host remoteIndex" (remote-index
collision, logged as info) and reclaim pruning. Constants: `MaxHostInfosPerVpnIp = 5`
("initial handshake and each host pair re-handshaking twice"), `MaxRemotes = 10`.
A hostmap entry carries the cert + remotes; a *duplicate identity* is not
membership-checked — any cert signed by the same CA is just another host as
far as crypto goes; uniqueness is enforced only at the VPN IP level.

## Static-map / re-handshake churn
- #1259 fix note: moving a UDP address between VPN addresses in
  static_host_map caused **rapid re-handshaking with an incorrect remote**.
- Handshake manager comment: "If we only have 1 remote it is highly likely
  our query raced with the other host registered within the lighthouse …
  Query again to short-circuit the promotion counter" — lighthouse races are
  expected and re-queried, meaning short wrong-IP windows are routine.

## Key rotation policy (discussion #1292)
Maintainer: host certs cannot be stacked (first one in a bundle wins); CA
rotation = bundle both CAs fleet-wide first. A rotated cert on a host whose
peers still cache the old remote is simply a *new* handshake from the same
VPN IP — the fingerprint line changes, hostmap entries update on success.
