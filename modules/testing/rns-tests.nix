# Offline RNS/borg harness checks. Kept out of the host aspects so the test
# fixtures and the VM gate never leak into a production host closure.
{ self, ... }:
{
  perSystem =
    { pkgs, lib, ... }:
    let
      constants = import ../global/_constants.nix;
      woody = self.nixosConfigurations.woody.config;
      pp = self.nixosConfigurations.pricklepants.config;
      ppPkgs = self.nixosConfigurations.pricklepants.pkgs;
      borgHash = constants.reticulum.identities.woody.borg;
      ppHash = constants.reticulum.identities.pricklepants.hash;

      # Use the host package set: same rns/rnsh version and the narrow unfree
      # predicate the reticulum module already sets for rns/lxmf.
      woodyPkgs = self.nixosConfigurations.woody.pkgs;
      rn = self.lib.rnsh {
        pkgs = ppPkgs;
        lxmf = false;
      };

      # Synthetic fleet: four identities (server fleet, borg listener, client,
      # intruder), a throwaway age key, and one sops file consumed by the real
      # sops-nix path. facts.json is the eval-time ledger for the tests.
      fixture =
        woodyPkgs.runCommand "rns-test-fixture"
          {
            nativeBuildInputs = with woodyPkgs; [
              age
              coreutils
              gnugrep
              gnused
              python3Packages.rns
              sops
            ];
          }
          ''
            set -euo pipefail
            export HOME=$PWD
            export XDG_CONFIG_HOME=$PWD/.config
            mkdir -p work
            cd work

            rnid -g server.id >/dev/null
            rnid -g client.id >/dev/null
            rnid -g borg.id >/dev/null
            rnid -g intruder.id >/dev/null

            age-keygen -o key.txt 2>/dev/null
            recipient=$(age-keygen -y key.txt)

            # The modules decode the sops value with `tr '_-' '/+' | base64 -d`,
            # i.e. URL-safe base64 of the raw RNS identity file.
            enc() { base64 -w0 "$1" | tr '+/' '-_'; }
            identity=$(enc server.id)
            borg_identity=$(enc borg.id)
            rpc_key=$(head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n')

            cat > plain.yaml <<EOF
            identity: "$identity"
            borg_identity: "$borg_identity"
            rpc_key: "$rpc_key"
            borg-test: "$(enc client.id)"
            EOF

            sops --encrypt --age "$recipient" \
              --input-type yaml --output-type yaml plain.yaml > reticulum.yaml

            hash() {
              rnid -i "$1" -p \
                | sed -n 's/^Identity Hash : <\([0-9a-f]\{32\}\)>$/\1/p'
            }
            dest() {
              rnid -i "$1" -H rnsh \
                | sed -n 's/.*rnsh destination for this Identity is <\([0-9a-f]\{32\}\)>.*/\1/p'
            }

            cat > facts.json <<EOF
            {
              "serverIdentityHash": "$(hash server.id)",
              "serverDestination": "$(dest server.id)",
              "clientIdentityHash": "$(hash client.id)",
              "clientDestination": "$(dest client.id)",
              "borgIdentityHash": "$(hash borg.id)",
              "borgDestination": "$(dest borg.id)",
              "intruderIdentityHash": "$(hash intruder.id)",
              "intruderDestination": "$(dest intruder.id)"
            }
            EOF

            mkdir -p "$out"
            cp key.txt reticulum.yaml facts.json \
              server.id client.id borg.id intruder.id "$out"/
          '';

      # Read the ledger back at eval time for the VM node options (destination
      # hash and allowlisted client hash). This is import-from-derivation; the
      # fixture is cheap and already built by the fast harness.
      facts = builtins.fromJSON (builtins.readFile "${fixture}/facts.json");
    in
    {
      packages.rns-test-fixture = fixture;
      packages.rns-test-rnsh = rn.rnsh;
      packages.rns-test-rnspython = rn.rnspython;
      packages.rns-test-shim = pp.programs.ssh.package;
      packages.rns-test-borg = ppPkgs.borgbackup;

      # Cheap contract gate: catches drift in the ADR-0015/0017 invariants
      # without a VM. The dynamic proof lives in checks.rns-fast/rns-vm.
      checks.rns-static =
        assert woody.services.reticulum.rnshBorg.enable;
        assert woody.services.reticulum.rnshBorg.expectedDestination == borgHash;
        assert woody.services.reticulum.rnshBorg.repoPath == "/var/lib/borgbackup/pricklepants";
        assert woody.services.reticulum.rnshBorg.allowIdentities == [ ppHash ];
        assert woody.systemd.services.rnsh-borg.serviceConfig.User == "borg";
        assert woody.systemd.services.rnsh-borg.serviceConfig.Group == "borg";
        assert woody.systemd.services.rnsh-borg.serviceConfig.CapabilityBoundingSet == "";
        assert
          woody.systemd.services.rnsh-borg.serviceConfig.ReadWritePaths == [
            "/var/lib/borgbackup/pricklepants"
            "/run/rnsh-borg"
          ];
        assert lib.hasInfix "--append-only --restrict-to-path /var/lib/borgbackup/pricklepants" (
          woody.systemd.services.rnsh-borg.script
        );
        assert lib.hasInfix "-a ${ppHash}" woody.systemd.services.rnsh-borg.script;
        assert lib.hasInfix "woody-borg-rns ${borgHash}" woody.environment.etc."reticulum/ssh-hosts".text;
        assert lib.hasInfix "rpc_key = @rpcKey@" woody.environment.etc."reticulum/config".text;
        assert pp.services.borgbackup.jobs.pricklepants.repo == "borg@woody-borg-rns:.";
        assert lib.hasInfix "/run/current-system/sw/bin/ssh" (
          pp.services.borgbackup.jobs.pricklepants.environment.BORG_RSH
        );
        pkgs.runCommand "rns-static" { } "touch $out";

      checks.rns-vm = import ../../tests/rns/vm.nix {
        inherit
          pkgs
          lib
          self
          fixture
          facts
          ;
      };
    };
}
