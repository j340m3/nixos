# Captive portal circumvention (Linux/NixOS)

## Problem
Public networks often use captive portals that intercept HTTP/DNS and require authentication (click-through, login) before allowing general internet access. On restrictive networks, even DNS may be filtered or portals block non-HTTP traffic until auth.

## Strategies
1. **Understand the network state**: Check if DNS works, what IPs are reachable, portal detection endpoints.
2. **DNS tunneling** (e.g. iodine): Tunnel IPv4 over DNS queries when only DNS is allowed. See [iodine-dns-tunnel](../sources/iodine-dns-tunnel.md).
3. **Hosts/DNS tricks** (dnsmasq, /etc/hosts): Control resolution of detection domains or redirect. See [hosts-file-tricks](../sources/hosts-file-tricks.md), [dnsmasq](../sources/dnsmasq.md).
4. **Proxies**: Use SSH SOCKS proxy, HTTP proxy once path exists.
5. **VPNs**: Connect to VPN after getting connectivity (or tunnel through DNS first). See [vpn-proxy-captive-portal](../sources/vpn-proxy-captive-portal.md).
6. **NixOS automation**: Package and configure via modules/services. See [nixos-module-patterns-networking](../sources/nixos-module-patterns-networking.md).

## Typical workflow
1. Connect to WiFi/Ethernet, get IP/DHCP info.
2. Test DNS resolution and connectivity to known hosts.
3. If blocked, try DNS tunnel (iodine) - need a domain you control with NS delegation to a server you control.
4. Once tunnel up, you may be able to reach portal or use tunnel as route.
5. Authenticate via browser through tunnel/proxy.
6. Establish VPN/proxy for general use.

## Caveats
- **Legality/terms**: Circumventing captive portals may violate terms of service of the network provider.
- **Security**: DNS tunnels are unencrypted by default; add VPN/SSH over tunnel. Proxies may leak data.
- **Reliability**: DNS tunneling is slow and depends on DNS relays; some networks block or rate-limit DNS strangely.
- **Setup complexity**: iodine requires external server/domain control.
- **NixOS specifics**: Need to handle DNS routing carefully (don't break tunnel), manage services with systemd, use declarative config.

## References
- [iodine-dns-tunnel](../sources/iodine-dns-tunnel.md)
- [dnsmasq](../sources/dnsmasq.md)
- [hosts-file-tricks](../sources/hosts-file-tricks.md)
- [vpn-proxy-captive-portal](../sources/vpn-proxy-captive-portal.md)
- [nixos-module-patterns-networking](../sources/nixos-module-patterns-networking.md)
