# TCP/443 SSH fallback (ticket 11): networks that permit nothing but 443
# still reach sshd, so an operator can `ssh -D` a SOCKS5 proxy without
# touching the API of the service that owns the TLS port.
#
# nginx peeks at the first bytes: a TLS ClientHello is routed by SNI to the
# existing HTTPS vhost, anything else (an SSH banner) goes to sshd. TLS with
# no SNI also lands on sshd; clients must send SNI.
{
  flake.modules.nixos.ssh443 =
    {
      config,
      lib,
      ...
    }:
    let
      cfg = config.services.ssh443;
    in
    {
      options.services.ssh443 = {
        enable = lib.mkEnableOption "the TCP/443 SSH fallback";

        port = lib.mkOption {
          type = lib.types.port;
          default = 443;
          description = "Public port carrying both TLS and SSH.";
        };

        sshPort = lib.mkOption {
          type = lib.types.port;
          # Fleet hosts move sshd off 22; follow the actual listener instead of
          # assuming it.
          default = lib.head config.services.openssh.ports;
          description = "Local sshd port for connections without TLS.";
        };

        tlsBackend = lib.mkOption {
          type = lib.types.str;
          default = "127.0.0.1:442";
          description = "Existing HTTPS vhost that TLS connections are passed through to.";
        };
      };

      config = lib.mkIf cfg.enable {
        services.nginx.enable = lib.mkDefault true;

        services.nginx.streamConfig = ''
          map $ssl_preread_server_name $ssh443_backend {
            default 127.0.0.1:${toString cfg.sshPort};
            "~." ${cfg.tlsBackend};
          }

          server {
            listen ${toString cfg.port};
            proxy_pass $ssh443_backend;
            ssl_preread on;
            proxy_connect_timeout 5s;
            proxy_timeout 1h;
          }
        '';

        networking.firewall.allowedTCPPorts = [ cfg.port ];
      };
    };
}
