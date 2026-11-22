# Hosts and dnsmasq tricks for captive portals

## /etc/hosts
Override DNS for specific names locally via `networking.extraHosts` on NixOS. Useful to redirect captive portal detection endpoints or to force resolution. ([hosts-file-tricks](../sources/hosts-file-tricks.md))

```nix
networking.extraHosts = ''
  192.168.1.100 captive.apple.com
  192.168.1.100 connectivitycheck.gstatic.com
'';
```
(Adjust IPs to point to a local responder or desired target.)

## dnsmasq
Lightweight DNS/DHCP/TFTP. Can provide local DNS, custom records, forwarding control. ([dnsmasq](../sources/dnsmasq.md))
- Use `services.dnsmasq` on NixOS to configure declaratively.
- Can serve entries from hosts file or custom config.
- Useful as local resolver when dealing with DNS hijacking.

## Considerations
- Captive portals often use HTTP redirects and specific DNS/HTTP checks; tricks depend on portal implementation.
- Some portals do DNS poisoning/hijacking — controlling local DNS/hosts may help.
- Combined with tunnels/proxies for full circumvention.
- NixOS makes these declarative and easy to manage as part of system config.
