# 11 — Fleet rendezvous

Type: task
Status: resolved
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

## Answer

Resolved 2026-12-02. Split across all three public hosts so no single failure
takes the bootstrap chain down.

- **WireGuard peer.** `just wg add mango` allocated `10.66.66.13/32` +
  `fd42:42:42::d/128`, generated the keypair and PSK inside the tool, and wrote
  them to `secrets/services/wireguard/{secrets,clients}.yaml`; no secret passed
  through git or argv. Full-tunnel client config: `just wg export mango --out
  <file>` (AllowedIPs `0.0.0.0/0, ::/0`).
- **Tang** (`modules/services/tang.nix`, host mrpotatohead, not the WG hub):
  `services.tangServer`, loopback `127.0.0.1:8443`, keys minted once into
  `/var/lib/tang`; public only as `https://tang.kauderwels.ch/adv` through
  nginx with ACME. The vhost forwards `Host` (Tang embeds the URL in the adv
  payload) and disables caching, so clients pin the real `thp`
  (`tang-show-keys 8443` on the host).
- **TCP/443 SSH fallback** (`modules/services/ssh443.nix`, pricklepants):
  nginx `stream` + `ssl_preread`; no SNI (an SSH banner) → sshd on 42069, any
  SNI → the existing 442 vhost. `AllowTcpForwarding` relaxed to `local` on that
  host so `ssh -D` yields SOCKS5.
- **iodine** (`modules/services/iodine.nix`, jessie): apex `y0u.pw` (shortest
  topdomain), tunnel `10.99.0.1/24`, udp+tcp 53 opened, password from sops
  (`secrets/services/iodine/secrets.yaml`) redirected into `iodined`'s stdin.
  Research and the delegation recipe:
  `docs/wiki/concepts/iodine-domain-delegation.md`.
- **Runbook**: `docs/user-actions.md` §5 — DNS records, deploy, verification,
  and the rotate/revoke table for WG, Tang and iodine.
- **Design artifacts**: `docs/wiki/concepts/iodine-domain-delegation.md`,
  `docs/wiki/sources/dns-tunnel-tools.md`.

Verification: `just check` green; `pricklepants`, `jessie` and `mrpotatohead`
evaluate (drvPath), and the generated configs show `default 127.0.0.1:42069`,
iodine `{"domain":"y0u.pw","ip":"10.99.0.1/24",...}` and the tangd ExecStart.

Operator steps left (not code): create `A tang.kauderwels.ch` → mrpotatohead,
`A ns1.kauderwels.ch` → jessie, delegate the apex `y0u.pw` NS to
`ns1.kauderwels.ch`, deploy, then verify and pin the thp for ticket 14.
