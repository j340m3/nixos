# 05 — Captive-portal and tunnel-transport inventory

Type: research
Status: resolved
Blocked by:

## Question

Build a cited inventory of captive-portal behaviour and evasion/transport
techniques to feed the login engine (13). Cover:

- detection (RFC 8908/8910, HTTP probes, DNS interception patterns);
- portal auth flows: click-through, terms, email, voucher, JS/captcha, SSO;
- transports: DNS, ICMP, HTTP/S CONNECT, WebSocket, QUIC, SSH, UDP wrappers;
- tools and server requirements: iodine, dnscat2, dns2tcp, ptunnel-ng,
  `ssh -D`, udp2raw, AmneziaWG, OMR `shadow`/`glorytun`;
- throughput/latency/MTU characteristics and detection/blocking behaviour;
- legal/ethical caveats and which techniques are safe to automate.

Write the findings to `docs/wiki/` (sources + a concept page) and link them from
the `## Answer` when resolved. Do **not** edit `index.md` or `log.md`; return the
one-line index entries instead.

## Answer

Resolved 2026-12-02. Nine pages in `docs/wiki/`:

- Detection: `concepts/captive-portal-detection.md` (plus
  `sources/rfc8908-8910-capport.md`, `sources/portal-detection-probes.md`).
- Auth flows: `concepts/captive-portal-auth-flows.md` (plus
  `sources/portal-auth-flows.md`).
- Transports: `concepts/tunnel-transports.md` (plus
  `sources/dns-tunnel-tools.md`, `sources/icmp-udp-tcp-tunnels.md`).
- Login-engine contract: `syntheses/portal-login-engine-inputs.md`.

**Findings.** CAPPORT (RFC 8908/8910) is authoritative when present but rarely
deployed; HTTP probes plus TLS validation are the primary classifier. A portal
that MITMs 443 with an unknown CA is hostile, not a login flow. Automate
click-through, terms, voucher and stored-credential flows only; hand off
JS/captcha/SSO/payment to a browser on the client device.

**Tunnels** are opt-in, reachability not throughput: iodine is the only measured
tool (43.6–677 kbit/s up, 131 kbit/s–2.46 Mbit/s down; unencrypted); ICMP/TCP/
UDP alternatives are slower or need special egress. Policy: never automate
payment, captcha, MFA/SSO, credential stuffing, MAC spoofing or quota evasion.

The state machine, classifier JSON contract, handler registry, time budgets and
fake-portal test matrix for ticket 13 are in the synthesis.

## Comments

- 2026-12-02: Research subagent failed with "Free usage limit reached" (quota exhausted; fallback model unavailable); returned to the frontier. Re-dispatch when quota is available.
