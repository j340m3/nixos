# Two-node VM gate for the borg-over-Reticulum path.
#
# This is the dynamic counterpart to tests/rns/link-test.sh: the fast harness
# drives rnsh and borg directly, while this test boots the real NixOS modules
# (reticulum, rnsh-borg, rnsh-ssh, sops) and proves the shipped wiring. The
# only test-only pieces are the synthetic sops fixture, the repo bootstrap, the
# explicit TCP link appended to the rendered rnsd config, and the two static
# eth1 addresses. The test driver's sshd is part of the NixOS test framework;
# no production sshd or nebula module is imported.
#
# Called from modules/testing/rns-tests.nix, which owns the fixture and the
# facts ledger.
{
  pkgs,
  lib,
  self,
  fixture,
  facts,
}:
let
  sopsModule = self.modules.nixos.sops;
  commonModules = [
    self.modules.nixos.reticulum-opts
    self.modules.nixos.reticulum
    self.modules.nixos.rnsh-ssh
    self.modules.nixos.rnsh-borg
    sopsModule
  ];

  # Append one interface to the config rendered by reticulum-identity.service.
  # A separate oneshot keeps reticulum.service's own sandbox untouched and
  # avoids a third production seam.
  testLinkService = linkLines: {
    wantedBy = [ "multi-user.target" ];
    after = [ "reticulum-identity.service" ];
    requires = [ "reticulum-identity.service" ];
    before = [ "reticulum.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ReadWritePaths = [ "/run/reticulum" ];
    };
    script = ''
      cat >> /run/reticulum/config <<'EOF'
      ${linkLines}
      EOF
    '';
  };
in
pkgs.testers.runNixOSTest {
  name = "rns-borg";

  # The shared reticulum module sets nixpkgs.config.allowUnfreePredicate for
  # rns/lxmf; the test framework's read-only pkgs would reject that.
  node.pkgsReadOnly = false;

  defaults =
    { pkgs, lib, ... }:
    {
      imports = commonModules;

      services.reticulum = {
        enable = true;
        sshHosts = {
          "testserver-borg-rns" = facts.borgDestination;
        };
      };

      # Never touch the real secrets tree: every secret used by the shared
      # modules is forced onto the synthetic fixture.
      sops = {
        # The default sops activation script runs too early (initrd) to read a
        # key staged at boot; use the systemd service so rns-test-sops-key can
        # install the key first.
        useSystemdActivation = true;
        # sops-nix rejects store paths for the age key, so stage the synthetic
        # key outside the store before sops-install-secrets runs.
        age.keyFile = "/var/lib/sops-nix/key.txt";
        defaultSopsFile = lib.mkForce "${fixture}/reticulum.yaml";
        secrets = {
          "reticulum/identity".sopsFile = lib.mkForce "${fixture}/reticulum.yaml";
          "reticulum/rpc_key".sopsFile = lib.mkForce "${fixture}/reticulum.yaml";
        };
      };

      systemd.services.rns-test-sops-key = {
        wantedBy = [ "sops-install-secrets.service" ];
        after = [ "local-fs.target" ];
        before = [ "sops-install-secrets.service" ];
        unitConfig.DefaultDependencies = false;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          ${pkgs.coreutils}/bin/install -d -m 0700 /var/lib/sops-nix
          ${pkgs.coreutils}/bin/install -m 0400 ${fixture}/key.txt /var/lib/sops-nix/key.txt
        '';
      };

      systemd.services.reticulum-identity.after = [ "sops-install-secrets.service" ];
      systemd.services.reticulum-identity.wants = [ "sops-install-secrets.service" ];

      services.borgbackup.package = pkgs.borgbackup;
      environment.systemPackages = [ pkgs.borgbackup ];

      networking.firewall.allowedTCPPorts = [ 4243 ];
      networking.useDHCP = false;

      virtualisation.memorySize = 512;
      virtualisation.cores = 1;
    };

  nodes.server =
    { pkgs, lib, ... }:
    {
      networking.hostName = "woody";
      networking.interfaces.eth1.ipv4.addresses = [
        {
          address = "192.168.1.1";
          prefixLength = 24;
        }
      ];

      services.reticulum.rnshBorg = {
        enable = true;
        repoPath = "/var/lib/borgbackup/test";
        expectedDestination = facts.borgDestination;
        allowIdentities = [ facts.clientIdentityHash ];
      };

      sops.secrets."reticulum/borg_identity".sopsFile = lib.mkForce "${fixture}/reticulum.yaml";

      users.groups.borg = { };
      users.users.borg = {
        isSystemUser = true;
        group = "borg";
        home = "/var/lib/borgbackup";
      };

      systemd.tmpfiles.rules = [
        "d /var/lib/borgbackup/test 0700 borg borg -"
      ];

      # No borg-server.nix in the test: initialize the repo directly so the
      # listener's WorkingDirectory exists before it starts.
      systemd.services.rns-test-repo = {
        wantedBy = [ "multi-user.target" ];
        after = [ "systemd-tmpfiles-setup.service" ];
        before = [ "rnsh-borg.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = "borg";
          Group = "borg";
          # borg writes its cache and security directories under $HOME;
          # /var/lib/borgbackup is not a writable home for the system user.
          RuntimeDirectory = "rns-test-repo";
          Environment = "HOME=/run/rns-test-repo";
        };
        script = "${pkgs.borgbackup}/bin/borg init --encryption=none /var/lib/borgbackup/test";
      };

      # A failed repo setup must fail the listener, not be masked by a
      # partially-initialized repository.
      systemd.services.rnsh-borg.requires = [ "rns-test-repo.service" ];

      systemd.services.rns-test-link = testLinkService ''
        [[Test Link]]
          type = TCPServerInterface
          enabled = yes
          listen_ip = 0.0.0.0
          listen_port = 4243
      '';
    };

  nodes.client =
    { pkgs, lib, ... }:
    {
      networking.hostName = "pricklepants";
      networking.interfaces.eth1.ipv4.addresses = [
        {
          address = "192.168.1.2";
          prefixLength = 24;
        }
      ];

      # The shim reads /run/reticulum/identity, so point the identity secret at
      # the fixture's allowlisted client key instead of the fleet identity.
      sops.secrets."reticulum/identity".key = lib.mkForce "borg-test";

      services.reticulum.rnshBorg.enable = false;

      environment.systemPackages = [
        (self.lib.rnsh {
          inherit pkgs;
          lxmf = false;
        }).rnsh
      ];

      systemd.services.rns-test-link = testLinkService ''
        [[Test Link]]
          type = TCPClientInterface
          enabled = yes
          target_host = 192.168.1.1
          target_port = 4243
      '';
    };

  testScript = ''
    start_all()

    server.wait_for_unit("reticulum.service")
    server.wait_for_unit("rns-test-repo.service")
    server.wait_for_unit("rnsh-borg.service")
    client.wait_for_unit("reticulum.service")
    client.succeed("ping -c 1 192.168.1.1")

    borg_env = (
        "BORG_REPO='borg@testserver-borg-rns:.' "
        "BORG_RSH=/run/current-system/sw/bin/ssh "
        "BORG_UNKNOWN_UNENCRYPTED_REPO_ACCESS_IS_OK=yes "
        "BORG_RELOCATED_REPO_ACCESS_IS_OK=yes"
    )

    # Path resolution is asynchronous; retry until the shim can reach the
    # listener and the remote borg serve answers.
    client.wait_until_succeeds(borg_env + " borg list", timeout=180)
    client.succeed(borg_env + " borg create ::vm /etc/hostname")
    client.succeed(borg_env + " borg list --short | grep -qx vm")

    # append-only blocks repository destroy.
    client.fail(borg_env + " borg delete --force")

    # restrict-to-path blocks a repo outside the listener's repoPath.
    client.fail(
        "BORG_REPO='borg@testserver-borg-rns:/tmp/outside' "
        "BORG_RSH=/run/current-system/sw/bin/ssh "
        "BORG_UNKNOWN_UNENCRYPTED_REPO_ACCESS_IS_OK=yes borg list"
    )

    # -C rejects any remote command line, even from the allowlisted client.
    # The group keeps rnsh's 255 from tripping pipefail; the grep is the check.
    client.succeed(
        "printf \"\" | { rnsh -m --rnsconfig /var/lib/reticulum "
        "-i /run/reticulum/identity ${facts.borgDestination} -- echo pwned "
        "2>&1 || true; } | grep -F 'Remote command line not allowed by listener'"
    )

    # The allowlist rejects an identity that is not in allowIdentities.
    client.succeed(
        "printf \"\" | { rnsh -m --rnsconfig /var/lib/reticulum "
        "-i ${fixture}/intruder.id ${facts.borgDestination} "
        "2>&1 || true; } | grep -F 'Identity not allowed'"
    )
  '';
}
