# VPNs and proxies for captive portal circumvention

## VPNs
- WireGuard: modern, simple, fast. NixOS has `networking.wireguard`, `wg-quick`, NetworkManager integration. Can route all traffic through tunnel after authentication.
- OpenVPN: mature, widely supported. Also configurable on NixOS.
- After connecting through DNS tunnel or after portal auth, VPN can provide encrypted path.

## Proxies
- SSH dynamic SOCKS proxy: `ssh -D <port> user@host` provides SOCKS5 proxy; route browser/apps through it.
- HTTP proxies (e.g. Privoxy), tor/socks proxies.
- Useful for tunneling specific traffic or when VPN not available.

## Captive portal workflow
1. Connect to network (get IP via DHCP)
2. DNS may work (or be limited) — try to resolve; if portal blocks, use DNS tunnel (iodine) over DNS
3. Once connectivity/path exists, authenticate to portal (via browser through tunnel/proxy)
4. Then use VPN/proxy for normal traffic

## NixOS considerations
- Need to ensure DNS is correct (some portals hijack DNS). May need to use DNS from DHCP or specific DNS.
- Routing: when using tunnels, need proper routes (avoid routing DNS through tunnel in some cases, or handle split routing).
- systemd-networkd/NetworkManager/networking options affect this.
