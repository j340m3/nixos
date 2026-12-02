---
title: nixpkgs flake.nix — lib.nixosSystem definition
url: https://raw.githubusercontent.com/NixOS/nixpkgs/master/flake.nix
kind: primary
accessed: 2026-10-17
---

# `lib.nixosSystem` (nixpkgs, master)

`nixosSystem` is defined in `nixpkgs/flake.nix` under `lib.extend`, as a thin
wrapper over `nixos/lib/eval-config.nix`:

```nix
nixosSystem = args:
  import ./nixos/lib/eval-config.nix (
    { lib = final; system = null;
      modules = args.modules ++ [ ({config, pkgs, lib, ...}: { config.nixpkgs.flake.source = self.outPath; }) ];
    } // removeAttrs args [ "modules" ]);
```

- Input `modules` is *appended to* by a small internal module that pins
  `nixpkgs.flake.source = self.outPath`; everything else (`specialArgs`,
  `system`, `pkgs`, ...) is passed straight through.
- Documented inputs: `modules` (list of paths/inline modules), `specialArgs`
  (extra args to all modules, "available in `imports` but can not be extended
  or overridden by the `modules`"), `modulesLocation`, and legacy `system` /
  `pkgs` (modern code should set `nixpkgs.hostPlatform` / `nixpkgs.pkgs`).
- `nixpkgs.lib` = nixpkgs standard library *plus* `nixosSystem` and
  `nixos` (e.g. `runTest`).
- The returned value is the full module-system evaluation result, hence
  `.config.system.build.toplevel` etc. (nixpkgs' own
  `checks.<sys>.nixosSystemAcceptsLib` accesses
  `config.system.build.toplevel` directly).

## Read in this repo

`mkHost` in `flake.nix:98-107` calls exactly this with `specialArgs.inputs` +
`specialArgs.constants` and a single host-folder module.
