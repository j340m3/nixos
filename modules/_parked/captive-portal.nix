{
  flake.modules.nixos.captive-portal =
    { config, lib, pkgs, ... }:
    let
      cfg = config.services.captivePortal;
    in
    {
      options.services.captivePortal = {
        enable = lib.mkEnableOption "captive portal circumvention helpers";

        iodine = {
          enable = lib.mkEnableOption "iodine DNS tunnel client";
          domain = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "Domain to tunnel to (e.g. t.example.com). Requires NS delegation to your iodine server.";
          };
          server = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "Nameserver/IP of DNS server to query (optional).";
          };
          passwordFile = lib.mkOption {
            type = lib.types.nullOr lib.types.path;
            default = null;
            description = "Path to file containing iodine password (keep out of store).";
          };
          extraFlags = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Extra flags passed to iodine.";
          };
          localIP = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "Local IP address for tunnel interface (optional).";
          };
        };

        dnsmasq = {
          enable = lib.mkEnableOption "dnsmasq helper for captive portal DNS control";
          extraConfig = lib.mkOption {
            type = lib.types.lines;
            default = "";
            description = "Extra dnsmasq configuration.";
          };
        };

        extraHosts = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
          description = "Extra static host mappings (merged into networking.extraHosts).";
          example = lib.literalExpression ''
            {
              "detectportal.firefox.com" = "127.0.0.1";
            }
          '';
        };

        sshSocksProxy = {
          enable = lib.mkEnableOption "SSH dynamic SOCKS proxy (ssh -D) helper service";
          user = lib.mkOption {
            type = lib.types.str;
            default = "nobody";
            description = "User to run ssh as.";
          };
          host = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "SSH host to connect to (user@host or host).";
          };
          port = lib.mkOption {
            type = lib.types.port;
            default = 9050;
            description = "Local SOCKS port to bind.";
          };
          extraArgs = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ "-N" "-o" "ServerAliveInterval=60" "-o" "ExitOnForwardFailure=yes" ];
            description = "Extra args for ssh.";
          };
          identityFile = lib.mkOption {
            type = lib.types.nullOr lib.types.path;
            default = null;
            description = "SSH identity file (optional).";
          };
        };
      };

      config = lib.mkIf cfg.enable {
        environment.systemPackages = lib.flatten [
          (lib.optional cfg.iodine.enable pkgs.iodine)
          (lib.optional cfg.dnsmasq.enable pkgs.dnsmasq)
          (lib.optional cfg.sshSocksProxy.enable pkgs.openssh)
        ];

        networking.extraHosts = lib.concatStringsSep "\n" (
          lib.mapAttrsToList (host: ip: "${ip} ${host}") cfg.extraHosts
        );

        services.dnsmasq = lib.mkIf cfg.dnsmasq.enable {
          enable = true;
          settings = { };
        };

        systemd.services.iodine-client = lib.mkIf cfg.iodine.enable {
          description = "Iodine DNS tunnel client";
          after = [
            "network-online.target"
            "nss-lookup.target"
          ];
          wants = [ "network-online.target" ];
          wantedBy = [ "multi-user.target" ];

          serviceConfig = {
            Type = "simple";
            Restart = "on-failure";
            RestartSec = 5;
            ExecStartPre = lib.mkIf (cfg.iodine.passwordFile != null) (
              pkgs.writeShellScript "iodine-prep" ''
                test -r ${cfg.iodine.passwordFile} || exit 1
              ''
            );
            ExecStart = ''
              ${pkgs.iodine}/bin/iodine \
                -f \
                ${lib.optionalString (cfg.iodine.passwordFile != null) "-P \"$(cat ${cfg.iodine.passwordFile})\""} \
                ${lib.concatStringsSep " " cfg.iodine.extraFlags} \
                ${lib.optionalString (cfg.iodine.server != null) cfg.iodine.server} \
                ${lib.optionalString (cfg.iodine.domain != null) cfg.iodine.domain}
            '';
            AmbientCapabilities = [ "CAP_NET_ADMIN" ];
            CapabilityBoundingSet = [ "CAP_NET_ADMIN" ];
          };
        };

        systemd.services.captive-portal-ssh-socks = lib.mkIf cfg.sshSocksProxy.enable {
          description = "SSH SOCKS proxy for captive portal bypass";
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "simple";
            User = cfg.sshSocksProxy.user;
            Restart = "on-failure";
            RestartSec = 5;
            ExecStart = ''
              ${pkgs.openssh}/bin/ssh -D ${toString cfg.sshSocksProxy.port} \
                ${lib.concatStringsSep " " cfg.sshSocksProxy.extraArgs} \
                ${lib.optionalString (cfg.sshSocksProxy.identityFile != null) "-i ${cfg.sshSocksProxy.identityFile}"} \
                ${cfg.sshSocksProxy.host}
            '';
          };
        };
      };
    };
}

