# Tang: network-bound disk-encryption key server for the Mango vault
# (ticket 11). tangd itself is loopback-only; the public face is an nginx
# vhost on 443 with a real ACME certificate, deliberately independent of
# WireGuard so the vault can be unlocked when the tunnel is down.
#
# Deliberately not nixpkgs' `services.tang`: that one is socket-activated with
# DynamicUser, and tangd-keygen insists on chowning keys to `tang:tang`, which
# a dynamic user cannot satisfy. This variant is a static user with a
# long-running tangd, so key generation is deterministic and only once.
{
  flake.modules.nixos.tang =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.tangServer;
      keyDir = "/var/lib/tang";
      # tangd derives the advertisement URL from the request Host header, so
      # the proxy must pass the public name through (see the vhost below).
      proxyPass = "http://127.0.0.1:${toString cfg.port}";
    in
    {
      options.services.tangServer = {
        enable = lib.mkEnableOption "the Tang network-bound disk encryption server";

        port = lib.mkOption {
          type = lib.types.port;
          default = 8443;
          description = "Loopback port tangd listens on (not opened in the firewall).";
        };

        domain = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "tang.kauderwels.ch";
          description = ''
            Publish Tang over HTTPS on 443 under this name, proxied by nginx
            with an ACME certificate. Requires the `acme` module and DNS for
            the name. Clients pin the thp returned by `tang-show-keys`.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        users.users.tang = {
          isSystemUser = true;
          group = "tang";
        };
        users.groups.tang = { };

        systemd.services.tang = {
          description = "Tang network-bound disk encryption server";
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" ];
          serviceConfig = {
            User = "tang";
            Group = "tang";
            # Immutable baseline: keys are generated once, never rotated by a
            # rebuild. Deleting the directory and restarting the unit mints a
            # new key set (the revoke-on-loss procedure in the runbook).
            StateDirectory = "tang";
            StateDirectoryMode = "0700";
            ExecStartPre = pkgs.writeShellScript "tang-keygen" ''
              if ! ls ${keyDir}/*.jwk >/dev/null 2>&1; then
                ${pkgs.tang}/libexec/tangd-keygen ${keyDir}
              fi
            '';
            ExecStart = "${pkgs.tang}/libexec/tangd -l -p ${toString cfg.port} ${keyDir}";
            Restart = "on-failure";
            RestartSec = 5;
            NoNewPrivileges = true;
            PrivateTmp = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            ReadWritePaths = [ keyDir ];
          };
        };

        services.nginx.enable = lib.mkDefault true;

        services.nginx.virtualHosts = lib.mkIf (cfg.domain != null) {
          ${cfg.domain} = {
            enableACME = true;
            forceSSL = true;
            locations."/" = {
              inherit proxyPass;
              extraConfig = ''
                # The adv payload embeds the URL tangd believes it is served
                # from; without this header clients are pointed at 127.0.0.1.
                proxy_set_header Host $host;
                proxy_set_header X-Forwarded-Proto https;
                # No caching: a stale adv hides keys and confuses clevis.
                proxy_buffering off;
                add_header Cache-Control "no-store" always;
              '';
            };
          };
        };
      };
    };
}
