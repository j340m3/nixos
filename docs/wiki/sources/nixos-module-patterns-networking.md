# NixOS module patterns for networking/captive portal tools

- NixOS Manual: modules, options, services configuration.
- Key options: `networking.extraHosts`, `services.dnsmasq`, `networking.wireguard.*`, `services.openvpn.servers`, etc.
- Custom modules: define options with `options`, configure with `config` when `cfg.enable`, use `systemd.services`, `environment.systemPackages`, `networking.interfaces`, etc.

## Common patterns
- Package installation: `environment.systemPackages = [ pkgs.iodine pkgs.dnsmasq ];`
- Systemd service: create `systemd.services.iodined` with ExecStart, after network.target, wantedBy multi-user.target.
- Networking: set up tun interfaces, routes, firewall rules (`networking.firewall`).
- Secrets: use sops-nix or age for passwords/keys (like iodine password).
- Conditional config: use `mkIf cfg.enable`.

## Example iodine service pattern (conceptual)
```nix
{ config, lib, pkgs, ... }:
let cfg = config.services.iodine-client;
in {
  options.services.iodine-client = {
    enable = lib.mkEnableOption "iodine DNS tunnel client";
    domain = lib.mkOption { type = lib.types.str; };
    passwordFile = lib.mkOption { type = lib.types.path; };
    nameserver = lib.mkOption { type = lib.types.nullOr lib.types.str; default = null; };
  };
  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ pkgs.iodine ];
    systemd.services.iodine-client = {
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        ExecStart = ''${pkgs.iodine}/bin/iodine -f -P "$(cat ${cfg.passwordFile})" ${lib.optionalString (cfg.nameserver != null) cfg.nameserver} ${cfg.domain}'';
        Restart = "on-failure";
      };
    };
  };
}
```
(Note: exact options/flags depend on setup; this is a pattern.)

## dnsmasq pattern
Use `services.dnsmasq` with `settings` or `extraConfig`. Can set `address=`, `server=`, etc.

## hosts pattern
As before, `networking.extraHosts`.

## Tips
- For captive portals, may need to start tunnel before full routing; consider ordering.
- Be careful not to break DNS resolution needed for tunnel.
- Test in isolated environment.
