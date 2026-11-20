{ inputs, ... }: {
  flake.modules.nixos.postgres-backup =
    {
      pkgs,
      config,
      lib,
      ...
    }:
    {

      services.postgresqlBackup = {
        enable = true;
        location = "/mnt/filen/services/postgres/backups/${config.networking.hostName}";
      };

      # rclone refuses to mount when it cannot open its own log file
      # ("Failed to open log file: open /var/log/rclone/filen/postgres.log").
      systemd.tmpfiles.rules = [
        "d /var/log/rclone/filen 0750 root root -"
      ];

      sops.secrets."filen/postgres.conf" = {
        format = "ini";
        sopsFile = ../../secrets/services/postgres/rclone.ini;
        #restartUnits = ["nebula@mesh.service"];
        owner = "postgres";
        group = "postgres";
        #path = "/etc/nebula/self.key";
        key = "";
      };

      environment.systemPackages = with pkgs; [
        rclone
      ];

      fileSystems."/mnt/filen/services/postgres" = inputs.self.lib.rcloneMount {
        device = "filen:services/postgres";
        configPath = config.sops.secrets."filen/postgres.conf".path;
        profile = "filen-service";
        uid = config.users.users.postgres.uid;
        gid = toString config.users.groups.postgres.gid;
        options = [
          #"_netdev"
          #"nofail"
          "noauto"
          "x-systemd.automount"
          "vfs-fast-fingerprint"
          "vfs-links"
          "vfs-cache-max-size=4G" # 60 GB disk: cap the cache, keep 2G free
          # Big sequential dumps are the one place upload_concurrency pays
          # off; 8 still halves the 8x16 in-flight POST burst.
          "filen-upload-concurrency=8"
          #"vfs-cache-poll-interval=30s"
          #"tpslimit=16"
          #"tpslimit-burst=32"
          "log-level=INFO"
          "log-file=/var/log/rclone/filen/postgres.log"
          "dir-perms=0770"
        ];
      };
    };
}
