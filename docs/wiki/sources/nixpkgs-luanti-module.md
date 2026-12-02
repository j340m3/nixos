---
title: nixpkgs game-server modules — luanti (minetest) module + bedrock module status
url: https://github.com/NixOS/nixpkgs/tree/nixos-unstable/nixos/modules/services/games ; https://github.com/NixOS/nixpkgs/issues/400136 ; https://github.com/NixOS/nixpkgs/commit/451ef3994777bb62b136cafd8e95ebbb36277b49
kind: primary
accessed: 2026-10-17
---

# nixpkgs luanti/minetest + bedrock module digest

## `nixos/modules/services/games/minetest-server.nix` (nixos-unstable, 2026-10)

Options under `services.minetest-server`: `enable`, `gameId` (e.g.
`voxelibre`; list via `minetestserver --gameid list`), `world` (path),
`configPath` (path; null → `~/.minetest/minetest.conf`) or `config`
(attrsOf anything → generated minetest.conf with multiline `"""` handling),
`logPath` (null → journald via stdout), `port` (null → default **30000**),
`extraArgs`.

Service shape: user/group `minetest`, `StateDirectory = "minetest"`,
`WorkingDirectory = /var/lib/minetest`, `Restart = "always"`,
`ExecStart = ${pkgs.luanti}/bin/luanti --server ...` — the **binary/package is
`luanti`**, the option is still `minetest-server`.

## Minetest → Luanti rename

- Commit `451ef39` (merged 2024-12-24, PR #355231): package `minetest` renamed
  to `luanti` (upstream name change, blog 2024-10-13), aliases
  `minetest`→`luanti`, `minetestserver`→`luanti-server`; 25.05 release note:
  "older references to minetest should be sunset".
- Module rename to luanti + `package` option: **still open** (issue #400136,
  stale as of 2025-10). NixOS wiki Talk page (2025-10-21) confirms
  `services.minetest-server` naming kept.

## Bedrock: there is NO nixpkgs module

`nixos/modules/services/games/` on nixos-unstable contains
`minecraft-server.nix` (java/vanilla single-server module) but **no
`minecraft-bedrock-server.nix`**. Bedrock module history is community-only:

- datakurre gist (2021) + grantbevis 1.17 update (2021) — patchelf'ing the
  proprietary `bedrock_server` zip; never merged into nixpkgs.
- adyxax blog (2024-04-13), "Deploying a Minecraft bedrock server on NixOS":
  settled on the **`itzg/minecraft-bedrock-server` Docker image via
  `virtualisation.oci-containers`** with a `/data` volume, `19132/udp`, and
  borg backups around a container stop/start — the exact pattern this repo's
  `modules/minecraft-bedrock.nix` follows (same image, same env-var config,
  same ALLOW_LIST_USERS Xbox-xuid scheme).

## `services.minecraft-server` (nixpkgs, java) for contrast

Single-server module: `declarative` flag gates `whitelist`/`serverProperties`,
`dataDir` default `/var/lib/minecraft`, `jvmOpts` default
`-Xmx2048M -Xms2048M`; openFirewall opens UDP serverPort + TCP serverPort
(+query/rcon when declarative). nix-minecraft supersedes it for multi-server
setups (its module asserts the two don't share a dataDir).
