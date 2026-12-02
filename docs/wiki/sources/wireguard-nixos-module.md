---
status: current (researched 2026-10-17)
source: https://www.wireguard.com/quickstart/ + https://wiki.nixos.org/wiki/WireGuard (rev 34584, 2026-08-31) + nixpkgs module source `nixos/modules/services/networking/wireguard.nix` (nixos-unstable, checked 2026-10-17)
topic: WireGuard basics and the exact semantics of nixpkgs' networking.wireguard module
---

# Source: WireGuard + NixOS networking.wireguard module

## WG basics (wireguard.com/quickstart)

- Identity = one Curve25519 keypair per *device*: `umask 077; wg genkey > priv && wg pubkey < priv > pub`. Key pairs are per-peer; not reusable across devices.
- Runtime model: `ip link add dev wg0 type wireguard` + `ip address add` + `wg setconf wg0 <conf>` (or one-liner `wg set wg0 listen-port 51820 private-key <f> peer <pub> allowed-ips <cidr> endpoint <ip:port>`), then `ip link set up`. `wg-quick` automates this dance from a `.conf` file.
- **PersistentKeepalive**: WG is silent when idle; behind NAT/stateful firewalls an idle peer loses its mapping, so set a keepalive interval. "A sensible interval that works with a wide variety of firewalls is 25 seconds" (the value this repo uses).
- Preshared keys (49-byte symmetric layer on top) are supported everywhere via `presharedKey`/`presharedKeyFile` options; generation is `wg genpsk` (wg(8) man page).

## AllowedIPs (NixOS wiki)

- Each peer's `AllowedIPs` = the destination ranges routed to **that** peer. Common forms: `/32` single host, `/24` subnet, `0.0.0.0/0`+`::/0` for full-tunnel proxy.
- "Allowed IPs should be unique to each peer. If there are peers whose allowed IPs overlap, traffic will only reach one of them."
- Default UDP port 51820; WG picks a random port if unset.

## nixpkgs `networking.wireguard` (module source, verified 2026-10-17)

- `networking.wireguard.enable` **defaults to `interfaces != {}`** — declaring one interface powers the module; the wiki examples that set it explicitly are redundant.
- Two backends: script-based default and `networking.wireguard.useNetworkd`. Script mode generates, per interface `n`: a **target unit** `wireguard-<n>.target` (`wantedBy = multi-user.target`) which wants the interface service and per-peer services; plus the interface service itself: `Type = oneshot`, `RemainAfterExit`, `after = [ "network-pre.target" ]`, `wants`/`before` `network.target`, `postStop` deletes the link. Peer units named `wireguard-<n>-<peer.name>...` — this is why peer slugs (`peer.name`) exist.
- Per-interface options: `ips`; `listenPort` (random if null); **`privateKey` (inlined → world-readable in store) vs `privateKeyFile`** — mutual-exclusion assertion, file variant recommended; `generatePrivateKeyFile` (wg genkey into `privateKeyFile` if missing); `preSetup`/`postSetup`/`postShutdown`/`preShutdown` (shell lines; wiki shows the NAT-masquerade pattern in `postSetup`); `mtu` (null → kernel default **1420 = 1500 − 80** WG overhead); `table` (default **"main"** — routing table the routes go into); `fwMark` (null default → `wg set fwmark`, for policy routing / full-tunnel); `socketNamespace`/`interfaceNamespace` (netns); `extraOptions`.
- `allowedIPsAsRoutes` (default **true**): for each allowedIP the setup runs `ip route replace <allowedIP> dev <iface> table <table>`; teardown deletes them. Wiki caveat "does not automatically configure routes" refers to the **endpoint** route (loop-routing problem) — not covered by the module.
- Peer options: `publicKey`, `presharedKey`/`presharedKeyFile` (mutually exclusive), `allowedIPs`, `endpoint`, `persistentKeepalive`, `name`, `dynamicEndpointRefreshSeconds`.
- Revocation without live `wg set`: remove the peer from the Nix config → rebuild → its peer unit and routes vanish (`wg set ... peer <pub> remove` equivalent); interface script only configures currently-declared peers.
- Wiki cross-module comparison (dated bias): "systemd.network is recommended due to its powerful configuration interface. wg-quick is suitable for common usage patterns. networking.wireguard seems to have issues with routing." — the flag is about client-side routing (endpoint route, DNS); server-side with explicit NAT it works (this repo runs all servers on it).
- Wiki troubleshooting: rpfilter trips WG clients (`networking.firewall.checkReversePath = "loose"` or disable); small-MTU networks need `mtu` < 1420.
