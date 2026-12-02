# Inputs for the Mango portal login engine (ticket 13)

Synthesis of the 2026-12-02 research for ticket 05. It converts the inventory
into a design contract for the boot-time uplink flow. Sources:
[RFC 8908/8910](../sources/rfc8908-8910-capport.md),
[detection probes](../sources/portal-detection-probes.md),
[auth flows](../sources/portal-auth-flows.md),
[DNS tools](../sources/dns-tunnel-tools.md),
[other tunnels](../sources/icmp-udp-tcp-tunnels.md); concepts:
[detection](../concepts/captive-portal-detection.md),
[auth](../concepts/captive-portal-auth-flows.md),
[transports](../concepts/tunnel-transports.md).

**Bottom line:** classify with CAPPORT first and HTTP probes second, never trust
association or the captive-assistant window; automate only click-through/terms/
voucher/stored-credential flows; hand off JS/captcha/SSO/payment to a real
browser on the client device; keep tunnels as an opt-in fallback because the
only measured one (iodine) delivers tens of kbit/s at 20–30 ms RTT and is
unencrypted.

## State machine

```
BOOT
 └─> SCAN/RANK (known > open; policy from ticket 15)
      └─> ASSOCIATE ──fail──> next candidate / SETUP_AP
           └─> DHCP ──fail──> next candidate
                └─> CLASSIFY
                     ├─ clean ──────────────> VERIFY ──> VPN_UP ──> MONITOR
                     ├─ captive(flow) ──────> AUTH ──ok──> VERIFY
                     │                          └─handoff─> WAIT_USER ──> CLASSIFY
                     ├─ no-internet ────────> SETUP_AP (explain)
                     └─ hostile (TLS MITM) ─> SETUP_AP + alert
MONITOR: probe every N s / on link event; on failure -> CLASSIFY (not re-associate)
```

Rules:

- `VERIFY` is mandatory before `VPN_UP` and before reporting "online". It is
  two clean HTTP probes plus one validated TLS connection
  ([detection](../concepts/captive-portal-detection.md)).
- `WAIT_USER` must keep the uplink associated. travelmate already does this: a
  detected portal keeps the uplink up so a login can happen
  ([travelmate](../sources/travelmate.md)).
- Never transition on "portal page said OK" or "captive assistant closed"
  ([openNDS](../sources/portal-auth-flows.md)).

## Classifier output contract

Every probe/classify pass returns one record, logged and cached per
BSSID + portal host:

```json
{
  "state": "clean|captive|no-internet|hostile",
  "confidence": "definitive|high|medium|low",
  "evidence": ["dhcp114", "http:302", "dns:wildcard", "tls:mitm"],
  "portal_url": "http://...",
  "api_url": "https://...",
  "flow_class": "click-through|terms|identity-form|credentials|voucher|mac-auth|sso|js-captcha|payment|unknown",
  "family": "ipv4|ipv6|both",
  "expires_in": 3600
}
```

`flow_class` drives handler selection; `evidence` makes field debugging
possible without packet captures.

## Handler registry

Keyed by `(ssid_glob, portal_host, flow_class)`, in priority order:

1. Native handler (shell) for `click-through`, `terms`, `voucher`,
   `credentials`, `identity-form`.
2. travelmate `.login` script, if the SSID/vendor matches one of the shipped
   scripts (`wifibahn`, `telekom`, `vodafone`, `generic-user-pass`)
   ([travelmate](../sources/travelmate.md)).
3. CAPPORT API client when `api_url` is present: read `captive`,
   `user-portal-url`, `seconds-remaining`, `can-extend-session`; use it for
   proactive re-auth ([RFC 8908](../sources/rfc8908-8910-capport.md)).
4. `handoff` for `sso`, `js-captcha`, `payment`, `unknown`.

Handler contract: `classify -> prepare (GET portal, scrape tokens) -> submit
(one POST) -> verify (independent probe) -> report {ok, retryable, reason}`.
Secrets come from sops/`script_args`, never argv visible in `ps`, never logs.

## Budgets and limits (single radio, 16 MB flash, 128 MB RAM)

- DHCP: ≤10 s; association: ≤15 s; each HTTP probe: 3–5 s; classify total:
  ≤20 s. Sequential, jittered, no parallel probes.
- Max 2 retries per handler, then `handoff`; exponential backoff on 429/403.
- Cache classification for 5 minutes per BSSID+portal; re-classify on any link
  event or probe failure.
- No headless browser, no Node/Python. Use `uclient-fetch` or `curl` +
  `ca-bundle` (already a travelmate dependency), `nft`, `ip`, `procd`.
- CPU: WireGuard on this SoC measured 19.4–35 Mbit/s
  ([mt7628 throughput](../sources/mt7628-throughput.md)). TLS/WebSocket
  tunnelling on a 580 MHz MIPS core is unmeasured and will be much slower;
  budget for it explicitly before promising a wstunnel fallback.

## Handoff UX (must not be a silent failure)

When the flow is not automatable:

1. Bring up the setup AP (or keep the existing AP) and serve a local page with
   the portal URL and a QR code.
2. Explain the reason: "this network needs a code from reception", "this portal
   requires a browser login", "payment required".
3. Because of NAT, the client's login normally authorises the router's IP/MAC
   and therefore the whole LAN — but do not promise this for portals that bind
   to a device fingerprint or enforce one device per voucher
   ([auth flows](../concepts/captive-portal-auth-flows.md)).
4. Poll `CLASSIFY` every 10–15 s while the page is open; close it on success.

## Test matrix against a local fake portal (ticket 13 requirement)

| Case | Fake portal behaviour | Expected transition |
|---|---|---|
| clean | 204 + expected bodies | `clean → VERIFY → VPN_UP` |
| click-through | 302 to form, POST accept, then 204 | `AUTH → VERIFY` |
| terms | checkbox + accept | `AUTH → VERIFY` |
| credentials | `auth_user`/`auth_pass`, wrong once then right | retry once, then success |
| voucher | `auth_voucher`, one-shot, reject second use | success, then refuse retry |
| 511 | status page with login button | classify as captive, login |
| JS redirect | meta refresh to `/login` | follow once, re-classify |
| captcha | page with captcha script | `handoff`, no POST |
| SSO | redirect to external IdP | `handoff` |
| DNS wildcard | every A → gateway | `captive`, evidence `dns:wildcard` |
| DNS NXDOMAIN | resolver refuses all | `no-internet`, try direct IP |
| 443 reset | 80 redirects, 443 RST | `captive`, HTTP-only flow |
| TLS MITM | 443 cert signed by unknown CA | `hostile`, alert, no credentials |
| ICMP drop | ping filtered | transport matrix records it |
| UDP drop | all UDP filtered | no QUIC/WG until login |
| portal expiry | 204 until T, then 302 | `MONITOR → CLASSIFY → AUTH` |
| CAPPORT | API `captive:true/false` | API drives state, probe confirms |

Run this matrix with `nft` rules on a Linux box (or a second OpenWrt VM), not on
the production uplink.

## What to build first

1. Classifier + evidence record (no auth) — highest value, testable offline.
2. Click-through/terms handler + independent verification.
3. CAPPORT client (small, high value when present, harmless when absent).
4. Credential/voucher handlers with sops storage and strict retry limits.
5. Handoff page/AP flow.
6. WireGuard handoff + monitor loop.
7. Tunnels last, behind an explicit opt-in flag (policy in
   [transports](../concepts/tunnel-transports.md)).

## Open questions

- Prevalence of RFC 8908 in real hotel/airport portals in 2026 — openNDS called
  client support "very far from universal" in 2022; no field data collected.
- Whether common hotel portals bind the session to a device fingerprint rather
  than the NAT source IP/MAC; this determines whether one client login really
  authorises the whole Mango LAN.
- Actual throughput of TLS/WebSocket tunnelling on MT7628NN; unmeasured.
- Whether the target portals redirect 443 at all; pfSense and openNDS both
  recommend against it, but vendor appliances may differ.
- Legal review of tunnel fallbacks per jurisdiction; this page states project
  policy, not legal advice.
