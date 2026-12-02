# 13 — Uplink and portal state machine

Type: prototype
Status: open
Blocked by: 05, 10

## Question

Implement the boot-time uplink flow:

1. scan and rank candidate networks (known > open; strict/permissive policy from
   15);
2. associate, get DHCP, detect whether a portal intercepts traffic;
3. run per-portal login scripts (travelmate `.login` plus custom handlers) and
   verify real internet access;
4. hand off to WireGuard, then re-evaluate and switch to a better network if one
   appears;
5. if no bootstrap network exists, spin up the setup AP.

Test against a local fake portal (no external network needed). Define the
fallback when a portal needs JS/captcha/SSO: manual setup-AP flow, not silent
failure.
