---
title: Nebula overlay mesh in this repo (modules/nebula.nix)
status: current (researched 2026-10-17)
sources: `nebula-defined-config`, `nebula-readme-certv2`, `nebula-github-issues`, repo files as cited
---

# Concept: Nebula overlay mesh (primary layer)

## Why Nebula here
ADR-0005 (`docs/adr/0005-nebula-overlay-mesh.md`): flat L3 overlay across
NAT/VPS hosts; CA-based identity means **adding a host rebuilds only that
host** (vs WireGuard/Headscale alternatives). Decentralized, no SaaS control
plane; multiple lighthouses for resilience. Upstream basis: readme/CA flow +
config semantics in `nebula-defined-config`.

## Roster and identity substrate (global/constants.nix)
- `host.<name>.ip` = the host's **Nebula IP** (cert-issued network): pricklepants
  10.0.0.1, woody .3, buzz .5, mrpotatohead .6, jessie .7. lenny/rex have no IP
  yet ("pending — ip.nebula lives in secrets/shared.yaml"); bully/slinky/zurg
  have certs in sops but no roster entry.
- `lighthouses = [pricklepants buzz jessie mrpotatohead]` — the "DNS/relay
  backbone". Only lighthouses carry `endpoints` (public `:4242` UDP, 4/6 each,
  DHCP/DHCPv6-leased, "re-enter the roster from `ip a` when a provider
  rotates one" — staleness is manual by design).
- `nebula.cidr = 10.0.0.0/24`, `nebula.port = 4242` (**UDP**),
  `nebula.dns = "pricklepants"` (the sole DNS server). **Note:** Reticulum also uses
  port `4242` in this repo, but over **TCP** (different transport/protocol), so
  they can coexist on the same port number.
- `nebula.staticMap self` = lighthouses minus self →
  `{ host.<h>.ip → host.<h>.endpoints }`, i.e. each host reaches the other
  three backbone nodes via pinned routable endpoints.
- Comment: "Certs remain the actual identity; only verified addresses go
  here."

> CONTRADICTION: ADR-0005 (accepted 2025-04, backfilled 2026-10-15) says
> buzz=10.0.0.1, pricklepants=10.0.0.5, DNS served by buzz:53, and "just two
> lighthouses (buzz, pricklepants)". `global/constants.nix` (current) has
> pricklepants=10.0.0.1 + DNS lighthouse, buzz=10.0.0.5, and **four**
> lighthouses. The ADR is stale relative to the roster; trust constants.nix
> and the module comment names, not the ADR IPs.

## Per-host wiring (modules/nebula.nix, unit `nebula@mesh.service`)
Imported by mesh members; **pricklepants and buzz define nebula inline**
instead (both set `isLighthouse = true` + `isRelay = true`, with the same
extra inbound holes: UDP/53 mesh DNS, TCP/42069 ssh, port 10050, icmp).
pricklepants has `lighthouse.serve_dns = true` (matches
`constants.nebula.dns`); buzz has `serve_dns = false` (ADR-0005's buzz-DNS
experiment is dead). Of the 4 roster lighthouses, jessie/mrpotatohead go
through the shared module and get WAN UDP/4242 opened via
`networking.firewall.allowedUDPPorts` (mkIf isLighthouse).
- `lighthouses = map host ip` and `relays = map host ip` — same 4 names:
  every backbone node is both lighthouse and relay ("You cannot relay to a
  relay" from `nebula-defined-config` does not bite because the *member*
  hosts list the relay IPs; the relay hosts themselves don't).
- `settings`: `cipher = "aes"`, `static_map.network = "ip"` (IPv4+IPv6 —
  required because endpoints include IPv6; upstream default is `ip4`),
  `punchy.punch = true` (+`respond` in the module; buzz inline adds
  `reload`), `dns.host = constants.nebula.dns ip, port 53` (client points at
  pricklepants' mesh IP).
- `staticHostMap = constants.nebula.staticMap <hostname>`.
- `firewall.outbound` = allow-all to the mesh CIDR (any proto/port);
  `firewall.inbound` = icmp from mesh CIDR only (the allow-all inbound rule
  is commented out — deliberate deny-by-default beyond ping).
- Both inline hosts replicate the same sops bindings; `nebula/ca_crt` has no
  `sopsFile` override anywhere → falls back to the repo default
  `secrets/shared.yaml` (`modules/common/sops.nix`).

## Secrets (names only; never decrypt casually)
- `sops.secrets."nebula/ca_crt"` → path `/etc/nebula/ca.crt`, sopsFile
  = repo default (fleet CA cert lives in `secrets/shared.yaml` top-level
  `nebula:` map).
- `sops.secrets."nebula/self_crt"` / `"nebula/self_key"` →
  `/etc/nebula/self.crt` / `self.key`, sopsFile =
  `secrets/hosts/<hostname>/secrets.yaml` → keys **`nebula/self_crt`,
  `nebula/self_key`** (present in all 10 hosts: bully, buzz, jessie, lenny,
  mrpotatohead, pricklepants, rex, slinky, woody, zurg).
- Inline hosts (buzz, pricklepants) use `/nix/persist/etc/nebula/*.crt` paths
  and CAP_NET_ADMIN/CAP_NET_BIND_SERVICE hardening; module hosts use
  `/etc/nebula/*` (tmpfs) + default owner nebula-mesh.
- All three secrets carry `restartUnits = ["nebula@mesh.service"]`: touching
  cert material restarts the daemon.
- Cert rotation: `scripts/rotate-secrets.py nebula-cert <host> --ca-cert
  <ca.crt> --ca-key <ca.key> --networks 10.0.0.0/24` — keygen +
  `nebula-cert sign -name <host>` + replaces both keys in sops + verifies
  round-trip. (Key rotation policy upstream: single host cert only, CA
  bundle stacking allowed — `nebula-readme-certv2`.)

## Log anatomy (what identity events look like)
Upstream stage-1 handshake lines carry the remote identity verbatim
(`nebula-readme-certv2`):
```
msg = "Handshake message received" certName = buzz certVersion = 2
fingerprint = <hex64> from = "<ip>:<port>" handshake = "map[stage:1 ...]"
initiatorIndex = <n> issuer = <CA-fingerprint>
```
Peer-side observations from the 2026-10-17 incident session (operator
briefing — treat as evidence, not doctrine: these strings came from the
session's journalctl views, not from committed files):
`certName=buzz ... coming from <wrong IP>` — the cert name was correct, the
*presenting host* was the clone. After the donor went offline its lighthouse
hostmap entry went stale → peers' tunnels to "buzz" showed `state:dead`.

## Failure anatomy of the incident (cross-checked with `nebula-github-issues`)
1. Host cloned from donor's dump → boots with donor's `self.crt/self_key`
   (certName=buzz, same fingerprint as donor).
2. Certs don't collide at signup: *any* cert signed by the CA is accepted;
   uniqueness is the VPN IP, not the name (`nebula-github-issues`).
3. Two "buzz"-addressed hosts punch from different public IPs; lighthouses
   see both; whoever handshook last wins the hostmap/DNS answer
   (`nebula-defined-config`: duplicate names → non-stable answers).
4. Stale endpoints compound it: peers whose static_host_map still has old
   lighthouse addresses keep dialing them; known class-upstream bug was
   "rapid re-handshaking with an incorrect remote" (#1259, fixed but
   recurrence possible on config edits).
5. Donor goes offline → hostmap remotes to "buzz" die; lighthouse still
   advertises the last-known-good remotes until the host learns better
   (lighthouse update ticks; v1.11 shortens this to immediate on
   lighthouse reconnect).
6. Recovery implied by `scripts/rotate-secrets.py` + `nebula-github-issues`:
   confine the clone first, then rotate the **donor's** cert (new
   fingerprint, same name/IP) and redeploy — stolen key material becomes
   worthless; then lighthouse hostmaps refresh. Verify by watching for a
   single `certName=buzz fingerprint=<one value>` across all `from=`
   sources. Full ordering: `syntheses/mesh-identity-conflicts.md`.

## Firewall semantics quoted from docs
`nebula-defined-config`: default deny all, allow-only rules, since v1.9.0
rules evaluate `port AND proto AND (ca_sha OR ca_name) AND (host OR group OR
groups OR cidr) AND local_cidr`. The repo rules use only `cidr` = mesh CIDR
(cert `groups` are unused on our certs — gain exists but unused).
