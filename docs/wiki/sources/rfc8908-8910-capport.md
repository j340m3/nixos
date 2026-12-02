# RFC 8908 / RFC 8910 — CAPPORT API and captive-portal identification

Primary sources, fetched 2026-12-02:

- RFC 8908, *Captive Portal API*, Standards Track, September 2020 —
  <https://www.rfc-editor.org/rfc/rfc8908.txt>
- RFC 8910, *Captive-Portal Identification in DHCP and Router Advertisements
  (RAs)*, Standards Track, September 2020 (obsoletes RFC 7710) —
  <https://www.rfc-editor.org/rfc/rfc8910.txt>

## RFC 8908 — the API

- The API is an **HTTPS** endpoint. "The API server endpoint MUST be accessed
  over HTTP using an https URI" and SHOULD use the default port
  (RFC 8908 §4). The client must validate the server certificate against the
  hostname provisioned by the network (§4.1).
- If certificate validation fails, the client "MUST NOT proceed with any of the
  behavior for API interaction" and should fall back to the legacy
  cleartext-redirect portal (§4.1). This is the design constraint for any
  implementation: **no TLS verification, no API use**.
- Media type is `application/captive+json`; the required top-level key is
  `captive` (boolean). Optional keys: `user-portal-url`, `venue-info-url`,
  `can-extend-session`, `seconds-remaining`, `bytes-remaining` (§5).
- `user-portal-url` is the page a human must visit; it MUST be TLS (§5).
  `seconds-remaining` / `bytes-remaining` are the portal's own session budget,
  counted in layer-3 bytes including IP headers (§5).
- Responses SHOULD be `Cache-Control: private` or `no-store` because the JSON
  can be per-client (§5). The API URI itself may be per-client and per-session
  (§4).
- Clients SHOULD re-query after satisfying the portal and treat missing/invalid
  JSON as "API not present", not as an error state (§5).
- The RFC explicitly notes that provisioning (discovery) is out of scope and is
  defined by RFC 8910 (§3).

## RFC 8910 — DHCP / RA provisioning

- Three options carry the **API endpoint URI** (not the user portal URL):
  DHCPv4 option **114**, DHCPv6 option **103**, IPv6 RA option **37**
  (§2.1–2.3). RFC 7710's option 160 is deprecated because Polycom devices used
  it for something else (§4.2, Appendix B).
- The URI SHOULD NOT be an IP literal; IPv4 option length is capped at 255
  bytes (§2).
- `urn:ietf:params:capport:unrestricted` means "this network has no captive
  portal"; clients may then skip time-consuming detection (§2).
- Clients that support the option SHOULD put it in the DHCP Parameter Request
  List; servers MAY send it unsolicited (§2).
- Crucially: "for the foreseeable future, captive portals will still need to
  implement interception techniques to serve legacy clients, and clients will
  need to perform probing to detect captive portals" (§2). **Absence of the
  option proves nothing.**
- Portals MAY content-negotiate and redirect clients that do not send
  `application/capport+json` in `Accept` to `user-portal-url` (§2).
- Security section: interception is described as "methods that are very similar
  to man-in-the-middle (MITM) attacks"; the option is meant to reduce the need
  for TLS hijacking, and clients can then avoid sending cookies/credentials
  before they know they are captive (§5).

## Spec inconsistency (not a behavioural contradiction)

RFC 8910 §2 says portals may look for `application/capport+json` in `Accept`,
while RFC 8908 registers `application/captive+json`. This is a typo in
RFC 8910; RFC 8908's IANA registration is authoritative. Implementations
should accept/send `application/captive+json` and may tolerate the typo.

## What this means for the login engine

- Prefer the API when present: one HTTPS GET gives `captive` plus the human
  portal URL, and `seconds-remaining` supports proactive re-auth.
- Treat DHCP/RA provisioning as an optimisation, never as the only detector.
- A portal that does not implement CAPPORT still looks exactly like the legacy
  case: HTTP interception plus a redirect. That is the common case in the field
  ([openNDS notes](portal-auth-flows.md) that few clients supported RFC 8908 as
  of 2022).
