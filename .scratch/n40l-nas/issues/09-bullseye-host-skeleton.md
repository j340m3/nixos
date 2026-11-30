# 09 — Bullseye host skeleton

Type: task
Status: open
Blocked by: 08

## Goal

Add `bullseye` to the flake as a normal fleet host with the storage-host role,
before any data is migrated.

## Work

1. Create `modules/hosts/bullseye/configuration.nix` and
   `modules/hosts/bullseye/flake-parts.nix` in the same shape as the other
   hosts.
2. Import the baseline aspects: `system-default`, `sops`, `nebula`,
   `run0-admin`, `node-exporter`, `smartd`, `artifact-update` with the local
   `nixos-upgrade` fallback, plus the storage aspects.
3. Add `bullseye` to `modules/global/_constants.nix` with mesh IP `10.0.0.9`
   and to `HOSTS.md`.
4. Set `networking.hostName = "bullseye"`, a unique `networking.hostId`, and
   the fleet's current `system.stateVersion`.
5. Boot layout: ext4 `/` and `/boot` on the 2.5" SSD, legacy GRUB, data pool
   imported with `boot.zfs.extraPools = [ "nas" ]`.
6. Add sops material for the host (Nebula identity and host secrets), SSH host
   keys, and the `borg` service account. Do not add `backup-client` to
   `bullseye`.
7. Firewall allowlist from spec §5.6: `42069/tcp` from LAN and the known borg
   client mesh IPs; `2049/tcp` from LAN and `10.0.0.12`; `445/tcp` from LAN;
   `9100/tcp` from `10.0.0.3`; `514/tcp` and `514/udp` from LAN and mesh.
8. Reserve the LAN address on the FRITZ!Box and confirm the host reaches the
   mesh with `10.0.0.9`.

## Acceptance

- `just check` passes with the new host.
- The host boots, has the expected hostname, and is reachable on the LAN and
  Nebula.
- SSH works from `woody` and `lenny`; borg port `42069` is reachable from the
  client mesh IPs.
- `node_exporter` is scraped by `woody`.
- The host can update itself with `woody` offline (artifact-update or local
  fallback).

## References

- Spec §3, §5.6, §5.7.
- ADR-0000, ADR-0012, ADR-0018.
