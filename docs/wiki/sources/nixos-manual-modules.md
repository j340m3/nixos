---
title: NixOS manual — "Writing NixOS Modules" + lib.modules (mkMerge/mkIf/mkOverride)
url: https://nixos.org/manual/nixos/stable/#sec-writing-modules
kind: primary
accessed: 2026-10-17
---

# NixOS manual "Writing NixOS Modules" + `lib/modules.nix`

The authoritative module-system reference: the chapter
[Writing NixOS Modules](https://nixos.org/manual/nixos/stable/#sec-writing-modules)
in the NixOS manual ("very unfortunately named" but authoritative — see the
NixOS Discourse self-help thread), backed by the implementation
`lib/modules.nix` in nixpkgs.

## Module structure

A module is a function returning `{ imports; options; config; ... }`:

```nix
{ config, pkgs, ... }: {
  imports = [ /* paths of other modules */ ];
  options  = { /* option declarations */ };
  config   = { /* option definitions */ };
}
```

- `config` = full system configuration; `pkgs` = Nixpkgs; `modulesPath` =
  location of nixpkgs `nixos/modules`. The `...` in the head is required so
  unknown args don't error.
- `imports` enumerates paths of other modules; a default set is defined in
  `nixos/modules/module-list.nix` and needs no import.
- Modules *declare* options (interfaces) and *define* options declared
  elsewhere (e.g. `pam.nix` declares `security.pam.services`, defines
  `environment.etc`).

## Priority/merging machinery (from `lib/modules.nix`, nixpkgs master)

```nix
mkIf   = condition: content: { _type = "if";      inherit condition content; };
mkMerge = contents:            { _type = "merge"; inherit contents; };
mkOverride = priority: content: { _type = "override"; inherit priority content; };
mkOptionDefault = mkOverride 1500;  # declaration default
mkDefault = mkOverride 1000;        # module-level default
defaultOverridePriority = 100;      # plain `config.foo = v;`
mkImageMediaOverride = mkOverride 60;
mkForce  = mkOverride 50;           # high priority (low value wins)
mkVMOverride = mkOverride 10;
```

**Lower priority value wins**; equal values conflict as "multiple values".
Example from the docstring: `mkOverride 20 1` loses to `mkOverride 10 2`.
`mkIf` does not drop content — it marks it conditional, so it only participates
when the condition holds and can still merge with other definitions.
`mkMerge` explicitly composes multiple definition trees in one module.

## Why both manual and wiki

The [NixOS wiki "NixOS modules" page](https://wiki.nixos.org/wiki/NixOS_modules)
is a readable mirror (structure, `mkOption`, `mkEnableOption`, `cfg =
config.<...>` convention, `disabledModules`) but cites the manual chapter as
its source 1 — cite the manual for authority, use the wiki for orientation.
