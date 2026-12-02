---
title: slackhq/nebula README + release notes + cert-v2/IPv6 upgrade guide
url: https://github.com/slackhq/nebula (README, releases) + https://nebula.defined.net/docs/guides/upgrade-to-cert-v2-and-ipv6
kind: primary
accessed: 2026-10-17
---
status: current (researched 2026-10-17)

# slackhq/nebula — README, releases, certificates

## Version state (as of 2026-10-17)
Latest release **v1.11.2 (2026-09-22)**; v1.10 introduced the **v2 certificate
format (ASN.1)** + IPv6/multiple overlay addresses. v1 certs support exactly
one IPv4 address; v2 certs carry multiple IPv4/IPv6 (`networks`). All hosts
must be ≥ v1.10 before a network can run v2 certs; v1+v2 can coexist during
migration.

## PKI model (README)
1. `nebula-cert ca -name "..."` creates the CA (`ca.key` most sensitive; DO
   NOT distribute). Default CA lifetime 1 year.
2. `nebula-cert sign -name "host" -ip "10.x.x.x/24" [-groups "..."]`
   issues a host cert; defaults to expiring 1s before the CA. Curve25519
   default handshake curve (P256 optional / FIPS builds).
3. Each host gets `ca.crt` + own `{host}.crt/.key` + config; adding a host =
   signing one cert + one host's config (no fleet rebuild).
4. Identity: the certificate **name + networks**; the network CIDR lives in
   the cert, not only in the config.

## Handshake log anatomy (cert-v2 guide example, verbatim shape)
```
time = "..." level = info  msg = "Handshake message received"
certName = host-1  certVersion = 2  fingerprint = <hex>
from = "192.168.65.1:16583"  handshake = "map[stage:1 style:ix_psk0]"
initiatorIndex = 2138029252  issuer = ...
```
This is the fingerprint of the *remote* cert presented at each stage-1
handshake — the observability hook for identity confusion (same fingerprint
appearing from a new/unexpected `from=` source IP).

## Release notes relevant to stale endpoints / identity
- v1.11 (2026): "Trigger an immediate lighthouse update when reconnecting to
  or adding a lighthouse instead of waiting for the next update tick."
- Older release note: "Fix moving a udp address from one vpn address to
  another in the static_host_map which could cause rapid re-handshaking with
  an incorrect remote. (#1259)" — directly documents the failure class of
  stale static-map endpoints steering handshakes at the wrong remote.
- Upcoming: low-s assertion on cert signatures (GHSA-69x3-g4r3-p962).

## Rotating identity
Discussion #1292 (maintainer johnmaguire): only the **first** host certificate
in a bundle is used ("You cannot run with multiple host certs" for the host
side); CA bundles however may concatenate multiple CAs. Rotation order:
add new CA to every host's bundle → re-sign each host and swap pki.cert/key
(one at a time) → remove old CA last.
