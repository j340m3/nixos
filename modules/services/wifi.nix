{
  flake.modules.nixos.wifi =
    { config, lib, ... }:
    let
      # The networks the fleet joins. The name is both the NetworkManager
      # profile id and the upper-case prefix of the env vars the profile
      # consumes (`home` -> `$HOME_SSID` / `$HOME_PSK`).
      networks = {
        phone = {
          priority = 0;
        };
        home = {
          priority = 10;
        };
      };

      env = network: field: "${lib.toUpper network}_${lib.toUpper field}";

      profile =
        name:
        { priority, ... }:
        {
          connection = {
            id = name;
            type = "wifi";
            autoconnect = true;
            autoconnect-priority = priority;
          };
          wifi = {
            mode = "infrastructure";
            ssid = "$" + env name "ssid";
          };
          wifi-security = {
            key-mgmt = "wpa-psk";
            psk = "$" + env name "psk";
          };
          ipv4 = {
            method = "auto";
          };
          ipv6 = {
            method = "auto";
            addr-gen-mode = "stable-privacy";
          };
        };

      templateLine = name: field: "${env name field}=${config.sops.placeholder."wifi/${name}/${field}"}";

      templateLines = lib.concatMap (name: [
        (templateLine name "ssid")
        (templateLine name "psk")
      ]) (lib.attrNames networks);
    in
    {
      # Declared literally (not generated) so scripts/check-wifi-secrets.sh
      # can extract the paths without evaluating Nix.
      sops.secrets."wifi/phone/ssid" = { };
      sops.secrets."wifi/phone/psk" = { };
      sops.secrets."wifi/home/ssid" = { };
      sops.secrets."wifi/home/psk" = { };

      # The feature owns NetworkManager so importing it is enough.
      networking.networkmanager.enable = true;

      # ensureProfiles does `EnvironmentFile = environmentFiles` + envsubst on
      # the profile values, i.e. it needs KEY=VALUE dotenv lines - the raw sops
      # secret files parse as no assignments at all, so $PHONE_SSID/$HOME_SSID
      # expanded empty and NetworkManager rejected every profile with
      # "SSID length is out of range <1-32> bytes" (x41/day). Render a proper
      # dotenv file from the secrets during activation, before systemd starts.
      sops.templates."nm-wifi.env" = {
        content = lib.concatStringsSep "\n" templateLines + "\n";
        mode = "0400";
      };

      # generated in /run/NetworkManager/system-connections/
      networking.networkmanager.ensureProfiles = {
        environmentFiles = [
          config.sops.templates."nm-wifi.env".path
        ];
        profiles = lib.mapAttrs profile networks;
      };
    };
}
