# 05 — Captive-portal and tunnel-transport inventory

Type: research
Status: claimed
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
