# Architecture Decision Records

| ADR | Title | Status | Date |
|-----|-------|--------|------|
| [0000](0000-update-independence-with-opportunistic-cooperation.md) | Update independence with opportunistic cooperation | accepted (guiding principle) | 2024-12-18 |
| [0001](0001-single-flake-auto-discovered-hosts.md) | Auto-discovered host folders in a single flake | accepted | 2025-07-08 |
| [0002](0002-flake-parts-per-system-outputs.md) | flake-parts for perSystem outputs | accepted | 2026-10-14 |
| [0003](0003-floating-lock-hourly-autoupgrade.md) | Push-to-GitHub delivery with hourly autoUpgrade and floating inputs | accepted | 2024-12-18 / 2025-04-15 |
| [0004](0004-sops-nix-per-host-secrets.md) | sops-nix with per-host secrets files | accepted | 2025-04-01 |
| [0005](0005-nebula-overlay-mesh.md) | Nebula mesh as the overlay VPN | accepted | 2025-04-15 |
| [0006](0006-identity-keys-pubs-plaintext-privs-sops.md) | Identity keys: pubs plaintext, privs in sops | accepted | 2026-10-05 |
| [0007](0007-upgrade-health-auto-rollback.md) | Upgrade-health auto-rollback on headless hosts | accepted | 2026-10-03 |
| [0008](0008-wireguard-peers-plaintext-json.md) | WireGuard peers driven by committed plaintext JSON | accepted | 2026-10-14 |
| [0009](0009-disko-bootstrap-images.md) | Disko bootstrap images incl. impermanence variant | accepted | ~2025 |
| [0010](0010-eval-only-per-host-checks.md) | Eval-only per-host flake checks as the fast CI gate | accepted | 2026-10 |
| [0011](0011-split-hosts-graphical-headless.md) | Split hosts/ into graphical and headless classes | accepted | 2025-10-07 |
| [0012](0012-neglect-tolerance.md) | Neglect tolerance — hosts survive six months unattended | accepted (guiding principle) | 2026-10-18 |
| [0013](0013-stay-nixos-vps-diet-guard.md) | Stay NixOS on the 10G disk VPS, diet the closure instead | accepted | 2026-10-19 |
| [0014](0014-dendritic-flake-parts-migration.md) | Adopt the dendritic pattern with flake-parts (canonical restructure) | accepted (complete 2026-10-24) | 2026-10-21 |
| [0015](0015-borg-over-reticulum-rnsh-bridge.md) | Migrate borg backup transport to reticulum (dedicated rnsh-borg bridge) | accepted | 2026-11-07 |
| [0016](0016-unify-aspects-dedupe.md) | Unify copy-paste host configuration into aspects, collectors, flavors | accepted | 2026-11-11 |
| [0017](0017-harden-borg-over-reticulum.md) | Harden borg-over-Reticulum after adversarial audit | accepted | 2026-11-13 |
| [0018](0018-artifact-first-updates.md) | Artifact-first updates for memory-starved hosts | accepted | 2026-11-13 |
| [0019](0019-slinky-nixos-uconsole.md) | Slinky migrates to nixos-uconsole, dropping oom-hardware | accepted | 2026-11-13 |
| [0020](0020-keep-flake-lock-local.md) | Keep flake.lock local; keep flake.nix tracked | accepted | 2026-11-22 |
| [0021](0021-rns-borg-test-harness.md) | Offline test harness for borg over Reticulum | accepted | 2026-11-27 |
| [0022](0022-woody-quiet-hours.md) | Quiet hours for woody | accepted | 2026-11-27 |
| [0023](0023-woody-always-capped.md) | Always-on power cap for woody | accepted | 2026-12-15 |

All ADRs were backfilled on 2026-10-15 from existing code and
docs; dates are the original decision/implementation dates from git history
where known. Decisions are numbered in review order, not chronological order;
ADR-0000 is the umbrella principle and is placed first.
