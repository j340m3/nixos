# Host aspect (ADR 0014): the module list is assembled by lib.mkNixos
# (modules/nix/lib.nix) from flake.modules.nixos.mrpotatohead; the
# flake-parts.nix one-liner next to this file declares the host into the
# flake. inputs close over the head args. Two-file host: the disko layout
# is inlined below — no host-local glue.
{ inputs, lib, ... }:

{
  flake.modules.nixos.mrpotatohead =
    {
      modulesPath,
      lib,
      pkgs,
      ...
    }:
    {
      imports = [
        inputs.disko.nixosModules.disko
        inputs.sops-nix.nixosModules.sops
        inputs.nixos-facter-modules.nixosModules.facter
        (modulesPath + "/installer/scan/not-detected.nix")
        (modulesPath + "/profiles/qemu-guest.nix")
        (modulesPath + "/profiles/minimal.nix")
        (modulesPath + "/profiles/headless.nix")
        inputs.self.modules.nixos.vps-guest
        inputs.self.modules.nixos.hardening

        inputs.self.modules.nixos.system-default
        inputs.self.modules.nixos.donquezz
        # roster lighthouse -> the lighthouse flavor (relay enabled, empty
        # lighthouse/relay self-lists) instead of the plain member aspect
        inputs.self.modules.nixos.nebula-lighthouse
        inputs.self.modules.nixos.node-exporter
        inputs.self.modules.nixos.run0-admin
        inputs.self.modules.nixos.logging
        inputs.self.modules.nixos.nextcloud
        inputs.self.modules.nixos.wireguard
        # Ticket 11: Tang + its ACME-fronted HTTPS vhost. Deliberately not the
        # WireGuard hub, so a hub outage does not also block vault unlock.
        inputs.self.modules.nixos.acme
        inputs.self.modules.nixos.tang

      ];

      # Inlined from ./_disk-config.nix (zero host-local glue, ADR 0014):
      # bios-boot-capable gpt layout, ESP + btrfs root on LVM.
      disko.devices = {
        disk.disk1 = {
          device = lib.mkDefault "/dev/vda";
          type = "disk";
          content = {
            type = "gpt";
            partitions = {
              boot = {
                name = "boot";
                size = "1M";
                type = "EF02";
              };
              esp = {
                name = "ESP";
                size = "500M";
                type = "EF00";
                content = {
                  type = "filesystem";
                  format = "vfat";
                  mountpoint = "/boot";
                };
              };
              root = {
                name = "root";
                size = "100%";
                content = {
                  type = "lvm_pv";
                  vg = "pool";
                };
              };
            };
          };
        };
        lvm_vg = {
          pool = {
            type = "lvm_vg";
            lvs = {
              root = {
                size = "100%FREE";
                content = {
                  type = "filesystem";
                  format = "btrfs";
                  mountpoint = "/";
                  mountOptions = [
                    "compress-force=zstd"
                    "nosuid"
                    "nodev"
                  ];
                };
              };
            };
          };
        };
      };

      # Ticket 11: Tang on loopback :8443, public only as
      # https://tang.kauderwels.ch/adv (ACME, thp-pinned by clients).
      services.tangServer = {
        enable = true;
        domain = "tang.kauderwels.ch";
      };

      # WG NAT masquerades out the WAN iface (module default is jessie's eth0)
      networking.nat.externalInterface = "ens6";

      sops.age = {
        #keyFile = "/var/lib/sops-nix/key.txt";
        sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
      };

      boot.loader.grub = {
        # no need to set devices, disko will add all devices that have a EF02 partition to the list already
        # devices = [ ];
        efiSupport = true;
        efiInstallAsRemovable = true;
        # menu has to be reachable on the provider console long enough to pick the
        # previous generation when a new kernel does not come up
        extraConfig = ''
          serial --unit=0 --speed=115200 --word=8 --parity=no --stop=1
          terminal_input --append serial
          terminal_output --append serial
        '';
      };
      boot.loader.timeout = 15;
      # headless.nix keeps the kernel on the vga text console, this adds serial
      boot.kernelParams = [
        "console=tty0"
        "console=ttyS0,115200n8"
      ];
      services.openssh.enable = true;

      facter.reportPath =
        if builtins.pathExists ./facter.json then
          ./facter.json
        else
          throw "Have you forgotten to run nixos-anywhere with `--generate-hardware-config nixos-facter ./facter.json`?";

      environment.systemPackages = map lib.lowPrio [
        pkgs.curl
        pkgs.gitMinimal
      ];

      # Root SSH is off fleet-wide (PermitRootLogin no via the ssh aspect);
      # root rescue on this host is the serial console.

      # modules/_hardening.nix minus two settings that are unsafe on this VPS.
      # forcePageTableIsolation adds pti=on, which panics the boot on a CPU that
      # does not report PTI; this AMD EPYC guest reports smep/smap but no pti.
      # killUnconfinedConfinables kills unconfined processes that enter a confined
      # profile, which is the nginx/php-fpm path nextcloud runs on.
      security.forcePageTableIsolation = false;
      security.apparmor.killUnconfinedConfinables = false;

      # modules/_hardening.nix asks for strict reverse path filtering (1), which
      # also drops packets that arrive on a different interface than the route to
      # their source suggests, e.g. over nebula. Loose (2) still rejects spoofed
      # sources. Set both to 1 to go strict.
      boot.kernel.sysctl = {
        "net.ipv4.conf.all.rp_filter" = 2;
        "net.ipv4.conf.default.rp_filter" = 2;
      };

      # logs process execs and writes to privilege files, so a compromised service
      # leaves a trail. failureMode stays printk, no -e 2: nothing to test here.
      security.auditd.enable = true;
      # never-side exclusions go first (audit processes rules in order and a
      # never match short-circuits). keep the execve trail for interactive
      # users (donquezz et al) and for root-run chains, but drop the three
      # forever-noisy classes that dominate audit.log (~48MB/3.5 days,
      # ~213k lines): dhcpcd (uid 996) execs the resolvconf chain on every
      # lease renewal, nextcloud php-fpm (uid 989) churns nextcloud-occ, and
      # uid/auid 4294967295 = kernel transition records around daemon forks
      # that carry no identity.
      security.audit.rules = [
        "-a never,exit -F arch=b64 -S execve -F uid=996"
        "-a never,exit -F arch=b64 -S execve -F uid=989"
        "-a never,exit -F arch=b64 -S execve -F auid=4294967295"
        "-a exit,always -F arch=b64 -S execve"
        "-w /etc/sudoers -p wa -k identity"
        "-w /etc/ssh/sshd_config -p wa -k identity"
      ];

      networking.firewall.enable = true;
      networking.hostName = "mrpotatohead";
      nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
      system.stateVersion = "24.05";

      # upgradeHealth.enable = true comes from inputs.self.modules.nixos.vps-guest.

      # ---- Advanced Configuration
      #

      # --- More Memory
      swapDevices = [
        {
          device = "/swapfile";
          size = 4096;
        }
      ];

      # lxmd's propagation role (message store + peer sync) is a large,
      # variable memory consumer on this VPS. Keep the delivery router for
      # direct messages, but leave store-and-forward to the other
      # lighthouses.
      services.reticulum.lxmf.propagationNode = false;

      # --- More space
      services.beesd.filesystems = {
        root = {
          hashTableSizeMB = 64;
          spec = "/";
          verbosity = "crit";
          extraOptions = [
            "--loadavg-target"
            "1.0"
          ];
        };
      };
    };
}
