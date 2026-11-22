# DNS tunneling with iodine

## Overview
iodine tunnels IPv4 over DNS (UDP 53). When only DNS queries are permitted (common in captive portals), iodine can provide IP connectivity through encoded DNS requests/responses. ([iodine-dns-tunnel](../sources/iodine-dns-tunnel.md))

## Setup requirements
- **Server side**: Public IP, control of a domain, delegate subdomain via NS to server. Run `iodined` with tunnel IP and domain. ([iodine-dns-tunnel](../sources/iodine-dns-tunnel.md))
- **Client side**: `iodine` client pointing to domain (and optionally relay nameserver). ([iodine-dns-tunnel](../sources/iodine-dns-tunnel.md))
- **Same protocol version** required.

## Configuration tips
- Use short subdomain names to maximize data capacity.
- Try different request types (`-T null/PRIVATE/txt/srv/mx/cname/a`) if autodetection gives poor performance.
- Use `-M` to reduce hostname length if relays are problematic.
- Force DNS mode with `-r` when testing locally.
- For routing all traffic: add route to nameserver via original gateway, set default route through tunnel, enable NAT on server. Remember traffic is unencrypted. ([iodine-dns-tunnel](../sources/iodine-dns-tunnel.md))

## NixOS module patterns
- Install package: `environment.systemPackages = [ pkgs.iodine ];`
- Create systemd service for client/server with proper dependencies (`network-online.target`), credentials (password file), and restart policy.
- Manage firewall/routes as needed.
- Use sops/agenix for password secrets.
- Consider separate modules for server/client. See [nixos-module-patterns-networking](../sources/nixos-module-patterns-networking.md).

## Performance/security notes
- Performance depends on latency/responsiveness of DNS relays; can be slow.
- No encryption — always tunnel VPN/SSH over it for sensitive traffic.
- Some "smart" DNS relays may interfere with certain record types.
- Delayed answers (lazy mode) improve performance but behavior varies.
- Timeouts can occur with impatient relays. ([iodine-dns-tunnel](../sources/iodine-dns-tunnel.md))
