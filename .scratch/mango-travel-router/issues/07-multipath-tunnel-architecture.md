# 07 — Multipath tunnel architecture

Type: research
Status: open
Blocked by:

## Question

Post-v1: how would we combine WAN ethernet, the WiFi STA and DNS/ICMP tunnels
into one logical uplink? Compare:

- OMR-style userspace multipath tunnel (`shadow`/`glorytun`) to a fleet VPS;
- kernel MPTCP + a TCP proxy on the VPS (only TCP benefits; WireGuard/UDP
  bypasses it);
- Linux `bonding` over `tun` devices (reordering, no latency awareness).

Cover server-side proxying, per-path latency/loss handling, carriage of UDP and
WireGuard, CPU cost on a 580 MHz single core, and an x86 PoC plan. Deliver a
recommendation and a kill criterion (what measurement says "not worth it").
This is a research track, not a v1 dependency.

## Comments

- 2026-12-02: Research subagent failed with "Free usage limit reached"; returned to the frontier. Re-dispatch when quota is available.
