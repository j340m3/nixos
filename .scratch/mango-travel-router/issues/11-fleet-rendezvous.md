# 11 — Fleet rendezvous

Type: task
Status: open
Blocked by:

## Question

Add the fleet side of the tunnel:

- a dedicated `mango` WireGuard peer on pricklepants, keys in sops, no secrets
  in git or argv;
- a TCP/443 SSH/SOCKS fallback and an iodine endpoint (delegated NS subdomain;
  confirm DNS control and pick the host);
- an HTTPS/443 reverse proxy for Tang with a valid certificate and pinned
  `thp`; no WG-only firewall for Tang;
- the rotate-on-loss procedure: revoke the WG peer (traffic), disable Tang and
  rotate/delete its old keys (vault), document both.

Deliver the repo/sops changes and a runbook section. Do not enable anything on a
host without the operator's deploy step.
