# NixOS module patterns for captive portal circumvention

## General approach
Create custom NixOS modules under your configuration (e.g. `modules/` or in flake) to declaratively enable circumvention tools. Follow standard module structure: options, config with `mkIf`. ([nixos-module-patterns-networking](../sources/nixos-module-patterns-networking.md))

## Common components
- **Packages**: Add to `environment.systemPackages`.
- **Services**: Use `systemd.services.*` for long-running clients/servers.
- **Networking**: Configure interfaces/routes via `networking.*`, firewall via `networking.firewall`.
- **Secrets**: Store passwords/keys in sops-nix/agenix, reference by path.
- **Dependencies**: Order services with `after/wants/requiredBy`.

## Example patterns
- **iodine client**: Service that reads password from file, connects to domain; needs network-online.
- **dnsmasq**: Use `services.dnsmasq` with declarative settings.
- **Hosts**: `networking.extraHosts` for static mappings.
- **VPN/SSH proxy**: Systemd services with user context if needed.

## Best practices
- Make modules toggleable with `enable` options.
- Keep secrets out of store (use secret files).
- Test routing/DNS carefully to avoid breaking connectivity.
- Consider split routing so DNS for tunnel goes correctly.
- Document setup (domain, server IP, etc.) in config comments or wiki.
- For client-side services on NixOS, modules make it reproducible across machines.

## References
- [nixos-module-patterns-networking](../sources/nixos-module-patterns-networking.md)
- [iodine-dns-tunnel](../sources/iodine-dns-tunnel.md)
- [dnsmasq](../sources/dnsmasq.md)
- [hosts-file-tricks](../sources/hosts-file-tricks.md)
- [vpn-proxy-captive-portal](../sources/vpn-proxy-captive-portal.md)
