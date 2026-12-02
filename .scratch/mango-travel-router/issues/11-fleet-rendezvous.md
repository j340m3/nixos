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
- firewall rules so Tang is reachable **only** through the WG interface;
- the rotate-on-loss procedure: revoke the peer, rotate the vault, document it.

Deliver the repo/sops changes and a runbook section. Do not enable anything on a
host without the operator's deploy step.
