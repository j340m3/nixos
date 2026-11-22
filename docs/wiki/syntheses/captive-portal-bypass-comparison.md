# Captive portal circumvention: comparison of approaches

| Approach | When to use | Pros | Cons | NixOS support |
|---------|-------------|------|------|---------------|
| DNS tunneling (iodine) | Only DNS allowed; need IP connectivity before auth or to bypass strict blocks | Works when HTTP blocked; can tunnel through DNS | Slow, unencrypted by default, requires external server+domain, complex setup | Package available; write custom module/service ([nixos-captive-portal-modules](../concepts/nixos-captive-portal-modules.md)) |
| /etc/hosts tricks | Specific detection endpoints need redirection/override | Simple, local, no external server needed for static mappings | Only affects DNS resolution for listed names; many portals use multiple checks | `networking.extraHosts` ([hosts-dns-tricks](../concepts/hosts-dns-tricks.md)) |
| dnsmasq local DNS | Need flexible DNS control, forwarding, or local records | Lightweight, configurable, can integrate with hosts | Doesn't tunnel traffic itself; needs upstream connectivity or combined with other tools | `services.dnsmasq` ([hosts-dns-tricks](../concepts/hosts-dns-tricks.md)) |
| SSH SOCKS proxy | Have SSH access through established path | Encrypted, flexible per-app routing | Needs SSH server reachable; setup after connectivity | Custom systemd service possible ([vpn-proxy-patterns](../concepts/vpn-proxy-patterns.md)) |
| VPN (WireGuard/OpenVPN) | After auth/path exists, need secure general access | Encrypted, full tunnel, good UX | Needs VPN server; may be blocked until portal auth; setup complexity | Native NixOS options/modules ([vpn-proxy-patterns](../concepts/vpn-proxy-patterns.md)) |

## Recommended strategy (client-side)
1. **Prepare**: Have iodine server/domain ready if planning DNS tunnel, or SSH/VPN access.
2. **Connect**: Join network, get IP.
3. **DNS control**: Set up dnsmasq/hosts if needed to handle detection.
4. **Tunnel**: If blocked, start iodine DNS tunnel.
5. **Authenticate**: Use browser through tunnel/proxy to complete captive portal auth.
6. **Secure**: Start VPN/SSH proxy over established path for normal use.

All steps can be automated via NixOS modules for reproducibility. See [captive-portal-circumvention](../concepts/captive-portal-circumvention.md).
