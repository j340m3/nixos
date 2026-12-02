# Captive-portal detection probes (vendor endpoints and OS behaviour)

Fetched/measured 2026-12-02. Two kinds of evidence are kept separate below:
**measured** (curl from an unrestricted workstation) and **documented**
(vendor/OS documentation).

## Measured: canonical probe responses

`curl -sS -m 8` from this workstation, HTTP only, no proxy:

| URL | Status | Bytes | Body | Remote IP |
|---|---|---|---|---|
| `http://captive.apple.com/hotspot-detect.html` | 200 | 69 | `<HTML><HEAD><TITLE>Success</TITLE></HEAD><BODY>Success</BODY></HTML>` | 17.253.15.155 |
| `http://connectivitycheck.gstatic.com/generate_204` | 204 | 0 | (empty) | 142.251.150.120 |
| `http://detectportal.firefox.com/success.txt` | 200 | 8 | `success\n` | 199.232.189.91 |
| `http://www.msftconnecttest.com/connecttest.txt` | 200 | 22 | `Microsoft Connect Test` | 2.22.91.140 |
| `http://nmcheck.gnome.org/check_network_status.txt` | 200 | 24 | `NetworkManager is online` | 199.232.189.91 |

These are the exact bodies a detector must compare against. Anything else —
a 200 with portal HTML, a 302 to a portal, a 511, or a connection reset — is
evidence of interception, not of connectivity. Note that
`detectportal.firefox.com` and `nmcheck.gnome.org` currently resolve to the same
CDN address (199.232.189.91); sharing an IP is not by itself suspicious.

## Documented: Windows NCSI

Source: Microsoft Learn, *Network Connectivity Status Indicator overview*
(updated 2025-02-25) —
<https://learn.microsoft.com/en-us/windows-server/networking/ncsi/ncsi-overview>

- NCSI sends an active HTTP probe and also does passive polling. Separate IPv4
  and IPv6 probes run in parallel; **if either succeeds, Windows reports
  internet**.
- The expected payload is `Microsoft Connect Test`. A response that does not
  match means "captive portal" when: the probe was not sent via a known proxy,
  a response arrived, and the payload differed.
- An HTTP 403 is treated as a proxy block, not as a captive portal.
- Probe hosts/contents live under
  `HKLM\SYSTEM\CurrentControlSet\Services\NlaSvc\Parameters\Internet`.
- Consequence for a router: Windows may report "internet" through IPv6 even
  when the IPv4 path is captured (or vice versa). Classify per address family.

## Documented: NetworkManager / GNOME

Source: `NetworkManager.conf(5)`, connectivity section —
<https://networkmanager.dev/docs/api/latest/NetworkManager.conf.html>

- Connectivity checking is opt-in in practice: `connectivity.enabled` defaults
  true but `connectivity.uri` is unset, so the check is disabled unless a distro
  sets a URI.
- Expected response: header `X-NetworkManager-Status: online`, or body starting
  with `connectivity.response` (default `NetworkManager is online`); an empty
  `response` accepts HTTP 204 or no data.
- Defaults: interval 300 s, timeout 20 s.
- Devices without global connectivity get a **+20000 route-metric penalty**, so
  a portal-bound Wi-Fi loses to WWAN until login. GNOME's portal helper is
  driven by this D-Bus state.
- Per-device checks use `SO_BINDDEVICE`; strict `rp_filter` breaks all but the
  best route (a real false-negative source).

## Documented: openNDS's list of client CPD URLs

Source: [openNDS howitworks](portal-auth-flows.md) (fetched 2026-12-02) —
<https://opennds.readthedocs.io/en/stable/howitworks.html>

Typical CPD URLs listed: `captive.apple.com/hotspot-detect.html`,
`connectivitycheck.gstatic.com/generate_204`,
`connectivitycheck.platform.hicloud.com/generate_204`, `www.samsung.com`,
`detectportal.firefox.com/success.txt`, "plus many more". The same page states
that CPD exists precisely so portals do **not** need to intercept port 443.

## Documented: what a portal does with the probe

Also openNDS howitworks:

- Default policy blocks everything, captures the first port-80 request, records
  client identity, allocates a token, and redirects the browser to the splash
  page.
- Pre-authenticated packets are dropped except for a walled-garden set and
  "a packet for destination port 80 at any address is redirected to port 2050".
- DHCP option 114 is enabled by default; RFC 8908 API support exists since
  openNDS 9.5, but "very few client devices support this API" (text dated
  September 2022).

## Reliability notes

- Probe endpoints are third-party infrastructure and can be blocked by content
  filters, CDNs, or DNS policy independently of a portal. A failed probe is not
  proof of captivity; corroborate with a second endpoint and with TCP/DNS
  behaviour.
- Captive Network Assistants cache results and may not re-probe after session
  expiry ([openNDS](portal-auth-flows.md) documents the "forget the network"
  workaround).
- Exact body matching is brittle across vendors; compare status + a stable
  substring, and treat any 2xx/3xx with an unexpected body as intercepted.
