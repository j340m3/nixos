# VPN and proxy patterns for captive portals

## When to use
After establishing basic connectivity (possibly via DNS tunnel) or to secure traffic, use VPNs or proxies. ([vpn-proxy-captive-portal](../sources/vpn-proxy-captive-portal.md))

## VPNs
- **WireGuard**: Simple, fast, modern crypto. NixOS supports via `networking.wireguard`, systemd, etc. Good for routing all traffic.
- **OpenVPN**: Widely supported, more configurable. Available on NixOS.
- Route all traffic through tunnel post-authentication for privacy/security.

## Proxies
- **SSH SOCKS**: `ssh -D 1080 user@host` creates SOCKS5 proxy on localhost:1080. Route apps/browsers through it.
- **HTTP proxies**: Privoxy, etc. for HTTP(S) traffic.
- Useful when VPN not possible or for selective routing.

## NixOS patterns
- Define systemd services for VPN clients/SSH proxies.
- Manage keys/certificates with sops-nix/agenix.
- Handle routing carefully (split tunneling vs full tunnel). May need custom routing tables/iptables.
- Ensure DNS doesn't leak outside tunnel depending on setup.
- See [nixos-module-patterns-networking](../sources/nixos-module-patterns-networking.md).

## Workflow
1. Get network access (DHCP)
2. If DNS blocked, start DNS tunnel (iodine)
3. Authenticate to captive portal (browser through tunnel or direct)
4. Start VPN/proxy through established path
5. Use system normally
