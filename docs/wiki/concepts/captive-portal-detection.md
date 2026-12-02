# Captive-portal detection (signals, confidence, algorithm)

Compiled 2026-12-02 for the Mango login engine (ticket 13). Sources:
[RFC 8908/8910](../sources/rfc8908-8910-capport.md),
[detection probes](../sources/portal-detection-probes.md),
[openNDS/pfSense auth flows](../sources/portal-auth-flows.md).

## The core mistake to avoid

"Associated + DHCP lease" is not connectivity. Neither is "the captive
assistant window closed" — openNDS documents that CPD browsers close the
landing page as soon as *any* internet access is detected, which can happen
before the portal session is actually usable
([portal auth flows](../sources/portal-auth-flows.md)). Detection must end with
an independent, end-to-end probe.

## Signal ladder (cheapest and most authoritative first)

| # | Signal | What it proves | Confidence |
|---|---|---|---|
| 0 | Link up, DHCP lease, default route | L2/L3 only | none |
| 1 | DHCPv4 opt 114 / DHCPv6 opt 103 / RA opt 37 | Portal API endpoint, or `urn:ietf:params:capport:unrestricted` | definitive if present |
| 2 | RFC 8908 API `captive` boolean | Captive or not, plus `user-portal-url` | definitive if cert validates |
| 3 | HTTP probe status + body | Interception vs clean egress | high with 2 endpoints |
| 4 | DNS behaviour (wildcard/forged/NXDOMAIN) | Whether DNS is intercepted or filtered | medium |
| 5 | TCP/UDP/ICMP port matrix | What the path permits (transport choice) | medium |
| 6 | Post-auth repeat of 3 + TLS to a known host | Real usable internet | high |

RFC 8910 is explicit that absence of provisioning proves nothing: portals still
intercept for legacy clients, and clients still need to probe
([RFC 8910](../sources/rfc8908-8910-capport.md)).

## Step 1 — provisioning

- Request DHCP option 114 in the Parameter Request List (e.g. `udhcpc -O 114`).
  The value is a URI, not the portal page; `urn:ietf:params:capport:unrestricted`
  means "no portal" and lets you skip HTTP probing.
- RA option 37 carries the same URI; DHCPv6 option 103 does too. If several are
  present and disagree, log it — RFC 8910 calls that a network configuration
  error.
- Do not require this step. Most consumer/hotel portals do not provision it
  (openNDS says few clients support the API, text dated 2022).

## Step 2 — CAPPORT API

```
GET <uri> HTTP/1.1
Host: <from uri>
Accept: application/captive+json
```

- HTTPS only, certificate validated against the provisioned hostname; on
  validation failure, abandon the API and fall back to probing
  ([RFC 8908](../sources/rfc8908-8910-capport.md)).
- Parse `captive`, `user-portal-url`, `seconds-remaining`, `bytes-remaining`,
  `can-extend-session`. Treat unknown keys as ignorable.
- A `captive: false` response is strong evidence; still run one end-to-end
  probe, because the API can be stale or per-client-session.

## Step 3 — HTTP probes

Use at least two independent endpoints; compare **status and body**, not just
reachability ([measured probe table](../sources/portal-detection-probes.md)):

| Endpoint | Clean response |
|---|---|
| `http://connectivitycheck.gstatic.com/generate_204` | 204, empty |
| `http://captive.apple.com/hotspot-detect.html` | 200, body contains `Success` |
| `http://detectportal.firefox.com/success.txt` | 200, `success` |
| `http://www.msftconnecttest.com/connecttest.txt` | 200, `Microsoft Connect Test` |
| `http://nmcheck.gnome.org/check_network_status.txt` | 200, `NetworkManager is online` |

Interpretation:

- 204/expected body → clean for that endpoint.
- 200 with portal HTML, 302/307 to another host, 511, or a body mismatch →
  intercepted; capture the `Location` and final URL as the portal URL.
- Connection reset/timeout on 80 but DNS works → port-80 filtering or a broken
  transparent proxy; try 443 and the port matrix.
- DNS failure (`NXDOMAIN`/`SERVFAIL`) → resolver policy problem, not necessarily
  a portal.
- A 403 can be a proxy/content filter, not a portal (Microsoft NCSI makes the
  same distinction).

Probe hygiene: 3–5 s timeout per request, ≤2 retries, jittered, and cache the
result per BSSID + portal URL for a few minutes. A booting router must not
generate a probe storm on a hotel network.

## Step 4 — DNS interception patterns

These are inference rules, not measured prevalence:

- **Wildcard/forged answers**: query several random labels plus a known name.
  If every A answer is the same address (often the gateway or portal IP), DNS
  is being rewritten. Strong portal signal.
- **Everything NXDOMAIN**: resolver reachable but refusing to resolve; either a
  walled garden before login or a filtered resolver.
- **Resolver is the gateway**: `resolv.conf` points at the portal; DNS may work
  only for walled-garden names. Test a name you control.
- **TTL anomalies**: uniform low TTLs (0–60 s) across unrelated names suggest a
  rewriting resolver.
- **TXT/NULL/long-label failures**: the resolver may permit A/AAAA but drop the
  record types DNS tunnels need; test before promising a DNS tunnel
  ([iodine's documented failure modes](../sources/dns-tunnel-tools.md)).
- **DoH/DoT blocked**: encrypted resolvers often fail before login because the
  portal cannot inspect them; this is expected, not a bug.

DNS answers alone cannot distinguish "portal" from "content filter". Combine
with the HTTP probe result.

## Step 5 — port/protocol matrix

Probe, in order, with short timeouts: UDP/53, TCP/53, TCP/80, TCP/443,
UDP/123 (NTP), ICMP echo, TCP/22, UDP/51820, UDP/443. Record outcome as
`open / reset / timeout / forged`. This matrix decides the transport ladder
([tunnel transports](tunnel-transports.md)):

- only 80/443 → WebSocket/TLS tunnel, or normal portal login.
- DNS only → DNS tunnel (slow, last resort).
- ICMP only → ptunnel-ng (rare; many networks drop ICMP).
- all UDP blocked → no QUIC, no WireGuard, no glorytun until login.

Also test IPv4 and IPv6 separately. pfSense's portal is IPv4-only, and Windows
NCSI accepts either family — so one family can look "online" while the other is
captive ([probes](../sources/portal-detection-probes.md)).

## Step 6 — post-auth verification

1. Repeat the HTTP probes and require two clean endpoints.
2. Open a TLS connection to a known host and validate the certificate (this
   catches transparent interception that fakes HTTP 200).
3. Re-query the CAPPORT API if it exists (`captive: false`).
4. If the portal exposes `seconds-remaining`, schedule re-auth before expiry
   rather than waiting for a failure.

Do not use "the browser closed" or "the portal page said OK" as success
criteria.

## Failure taxonomy for the state machine

| Symptom | Likely state | Next action |
|---|---|---|
| DHCP ok, all probes time out | blackholed / paywall / MAC not authorised | try portal URL, then handoff |
| 302 to portal on 80, 443 reset | classic HTTP portal | login flow |
| 511 response | RFC 6585 network auth required (openNDS status page) | login flow |
| DNS wildcard to gateway | pre-auth interception | login flow |
| DNS NXDOMAIN, no HTTP redirect | DNS filter or broken portal | try direct IP probe; handoff |
| probes clean, TLS MITM | hostile/transparent proxy | refuse, alert user |
| probes clean, API says captive | stale API / per-session state | trust probes, re-check API later |

## Mango-specific constraints

- 16 MB flash / 128 MB RAM: no headless browser, no Node, no Python by
  default. Detection must be shell + `uclient-fetch`/`curl` + `nft`/`ip`.
- One radio: probing competes with the uplink; keep it sequential and short.
- `ca-bundle` is a travelmate dependency, so TLS verification for the CAPPORT
  API and post-auth checks is feasible without new packages
  ([travelmate](../sources/travelmate.md)).
