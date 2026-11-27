# Carrier for the reticulum option tree (same pattern as mesh-ports):
# declared for every host via the mkNixos factory (modules/nix/lib.nix) so
# cross-aspect reach-ins (remote-builder.nix registers identityReaders)
# cannot break hosts that do not import the reticulum aspect (zurg,
# pre-2026-11-11).
_:

let
  constants = import ../global/_constants.nix;
in
{
  flake.modules.nixos.reticulum-opts =
    { config, lib, ... }:
    {
      options.services.reticulum = {
        enable = lib.mkEnableOption "Reticulum";

        # Destination ledger rendered to /etc/reticulum/ssh-hosts and consumed
        # by the ssh shim. Production default is the fleet roster; tests
        # override it with synthetic destination hashes (offline harness).
        sshHosts = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default =
            lib.mapAttrs' (h: v: lib.nameValuePair "${h}-rns" v.nix) constants.reticulum.identities
            // {
              "woody-borg-rns" = constants.reticulum.identities.woody.borg;
            };
          description = ''
            Name → RNS destination hash entries written to
            /etc/reticulum/ssh-hosts. Names containing `-rns` are dialled over
            rnsh by the ssh shim; other names fall through to real ssh.
          '';
        };

        lxmf.propagationNode = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Run lxmd's LXMF propagation-node role: store messages for offline
            peers and sync with other propagation nodes. When false, lxmd
            still runs as a delivery router for this host, but the message
            store and peer sync are disabled. Intended for memory-constrained
            hosts; Reticulum discovery is unaffected.
          '';
        };

        # Non-root rnsh listeners need to read the identity and rendered RNS
        # config; group "reticulum" grants exactly that.
        identityReaders = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = ''
            Users added to the `reticulum` group: can read the decoded fleet
            identity (/run/reticulum/identity) and the rendered
            shared-instance config (/run/reticulum/config). No write access.
            The borg listener is deliberately OUTSIDE this group (audit F3):
            it reads its own identity (sops reticulum/borg_identity) via
            group `rnsh-borg`, so the two listener accounts cannot read —
            and thus impersonate — each other.
          '';
        };

        rnshBorg = {
          enable = lib.mkEnableOption ''
            a second rnsh listener (separate identity, sops key
            `reticulum/borg_identity`) running `borg serve` as the borg user
            instead of exposing the root nix daemon to backup traffic
          '';

          repoPath = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/borgbackup";
            # mirrors the sshd accept side: clients cannot escape this tree
            description = "Directory the borg listener is restricted to.";
          };

          # The listener identity's rnsh destination hash, checked at unit
          # start (a stale identity otherwise crash-loops with an empty hash).
          # Production default is the roster constant; the offline harness
          # overrides it with a synthetic identity. Empty fails closed.
          expectedDestination = lib.mkOption {
            type = lib.types.str;
            default = constants.reticulum.identities.${config.networking.hostName}.borg or "";
            description = ''
              Expected rnsh destination hash of the borg listener identity.
              The unit refuses to start when this is empty or does not match
              the decoded identity.
            '';
          };

          allowIdentities = lib.mkOption {
            type = lib.types.listOf (lib.types.strMatching "[0-9a-f]{32}");
            default = [ ];
            description = "RNS identity hashes permitted as rnsh-borg clients.";
          };
        };
      };
    };
}
