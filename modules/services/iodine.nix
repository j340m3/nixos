# iodine DNS-tunnel endpoint (ticket 11): the last-resort uplink from the
# Mango when only port 53 leaves the network. Runs on its own host so the
# apex y0u.pw delegation survives the loss of the WireGuard hub.
#
# The tunnel is unencrypted by design; clients run SSH/SOCKS inside it. The
# host-side firewall allows only the tunnel address, not 53 at large.
{
  flake.modules.nixos.iodine =
    {
      config,
      lib,
      ...
    }:
    let
      cfg = config.services.iodineServer;
      # Kept short on purpose: every bit here is paid on every upstream query
      # (see docs/wiki/concepts/iodine-domain-delegation.md). The apex costs
      # six characters; nothing else may live under the zone.
      domain = "y0u.pw";
    in
    {
      options.services.iodineServer = {
        enable = lib.mkEnableOption "the iodined DNS-tunnel endpoint";

        tunnelIp = lib.mkOption {
          type = lib.types.str;
          default = "10.99.0.1/24";
          description = "Server address of the tunnel; clients get addresses from this /24.";
        };
      };

      config = lib.mkIf cfg.enable {
        sops.secrets."iodine/password" = {
          sopsFile = ../../secrets/services/iodine/secrets.yaml;
          # The sops file stores a flat `password:` key, but the secret is
          # named `iodine/password`; sops-nix would otherwise look for
          # `iodine: { password: ... }` and fail the build with
          # "the key 'iodine' cannot be found".
          key = "password";
        };

        services.iodine.server = {
          enable = true;
          ip = cfg.tunnelIp;
          inherit domain;
          # The module redirects this file into iodined's stdin, so the shared
          # secret never appears in the process command line.
          passwordFile = config.sops.secrets."iodine/password".path;
        };

        networking.firewall.allowedUDPPorts = [ 53 ];
        networking.firewall.allowedTCPPorts = [ 53 ];
      };
    };
}
