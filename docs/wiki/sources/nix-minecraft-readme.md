---
title: nix-minecraft README (Infinidoge)
url: https://github.com/Infinidoge/nix-minecraft
kind: primary
accessed: 2026-10-17
---

# nix-minecraft README digest

Flake-only repo (flake-compat included but untested). Status: current (researched 2026-10-17).

## Installation

```nix
imports = [ inputs.nix-minecraft.nixosModules.minecraft-servers ];
nixpkgs.overlays = [ inputs.nix-minecraft.overlay ];
```

This repo wires exactly that at `modules/minecraft-java.nix:10-11`; flake input
`github:Infinidoge/nix-minecraft` with `inputs.nixpkgs.follows = "nixpkgs"`
(`flake.nix:37-40`), pinned in `flake.lock` to rev
`ef9ae921161498a28b08fd4656ed44aff87cda67` (Infinidoge/nix-minecraft, master).

## Packages (under `legacyPackages` + some under `packages`)

- `vanillaServers.*`, `fabricServers.*`, `quiltServers.*`, `legacyFabricServers.*`,
  `paperServers.*`, `purpurServers.*`, `neoforgeServers.*`, `velocityServers.*`
  — all supported versions; `<name>.<name>` convenience attr = latest.
- `minecraftServers.*` = union of all the above (overlay replaces the nixpkgs attr).
- Paper/purpur offline builds need the vanilla jar linked to
  `cache/mojang_{version}.jar`; the jar is at the package's `vanilla` `vanillaJar` attr
  (paper/purpur otherwise download at runtime).
- Tools: `fetchPackwizModpack`, `fetchModrinthModpack`, `nix-modrinth-prefetch`,
  `collectFilesAt` (lib) — modpack servers; `collectFilesAt` on a derivation
  triggers IFD.

## Module `services.minecraft-servers` options (README)

- Top level: `enable`, `eula` (must be true, asserted), `openFirewall`
  (default for per-server), `dataDir` (default `/srv/minecraft`; per-server
  subdirs), `runDir` (default `/run/minecraft`, **deprecated** →
  `managementSystem.tmux.socketPath`), `user`/`group` (default `minecraft`),
  `environmentFile` (for `@varname@` substitution in `files`).
- `servers.<name>`: `enable`, `autoStart`, `openFirewall`, `restart`
  (systemd `Restart=`; README example names `restartIfChanged`-like semantics via
  `"always"` — with the tmux management system only `no`/`always` work reliably,
  and `always` means an in-game `/stop` auto-restarts),
  `enableReload`/`extraReload` (re-link symlinks/files instead of restart),
  `whitelist` (username → UUID map, only with `serverProperties.white-list = true`),
  `operators`, `bannedPlayers`, `serverProperties`, `package`,
  `jvmOpts` (e.g. `-Xms6144M -Xmx8192M`), `symlinks` (derivation → symlink into
  data dir; auto-formats yaml/json/props/toml/ini/txt via `.value`),
  `files` (copied, writable, `@var@` substitution).
- Console = tmux socket `/run/minecraft/<name>.sock`;
  `tmux -S <sock> attach`.

## Notes

- Deprecation policy: deprecated code warns for ≥1 month, then removal
  (see CHANGELOG.md). The module evolved since this README: option names to
  trust are in `sources/nix-minecraft-module-source.md`.
