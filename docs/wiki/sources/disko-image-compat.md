---
status: current (researched 2026-10-17)
source: https://github.com/NixOS/nixpkgs/issues/447074 (2025-09-29) + https://github.com/nix-community/disko/issues/1114 (2025-08-29) + disko PR #1116 (merged 2025-09-01) + disko master `lib/make-disk-image.nix` (checked 2026-10-17)
topic: the aggregateModules / kernel-modules split breakage behind this repo's image-build compat overlay
---

# Source: disko image-build kernel-target breakage

## nixpkgs #447074 — kernel modules get their own output

Filed 2025-09-29 against nixpkgs-unstable (25.11 era) by fzakaria: `nixos-rebuild` fails because the module directory comes out empty. ElvishJerricco (contributor): "nixos-unstable contains a breaking change to the kernel expressions. Now kernel modules exist in their own separate output, which the nixos modules in 25.05 do not account for." Symptom across the ecosystem: builders that consumed a bare `kernel` derivation then fail in `kernel-modules-shrunk` with `Can not derive a closure of kernel modules because no modules were provided.` A 2025-12-23 comment confirms it "is still a problem on stable release 25.11" for some code paths.

## disko #1114 → PR #1116

disko's `lib/make-disk-image.nix` passes a module tree built with `pkgs.aggregateModules [...]` as vmTools' `kernel`; after the nixpkgs split, `vmWithDisko` (and image builds) failed in `kernel-modules-shrunk`. Fixed by PR #1116 (merged, issue closed 2025-09-01): the aggregate now includes

```nix
kernel = pkgs.aggregateModules (
  [ cfg.kernelPackages.kernel ]
  ++ lib.optional (cfg.kernelPackages.kernel ? modules) cfg.kernelPackages.kernel.modules
  ++ lib.optional (zfs involved) cfg.kernelPackages.<zfs-module-attr>
);
```

(zfs part conditional on `kernel ? modules` semantics). disko master still **does not** set vmTools' `kernelModules` attribute and the aggregate carries no `passthru.target`.

## Relation to this repo's overlay

`flake.nix:170-188` comments: "disko passes a module tree (`aggregateModules`) to vmTools as its `kernel`. Newer nixpkgs rejects a `kernel` without a `target` attribute and expects module trees via `kernelModules`, which disko does not set yet. Tagging the aggregate restores the previous behaviour." The overlay patches the `pkgs.aggregateModules` *function* to `overrideAttrs { passthru.target = "bzImage"; }` on whatever it returns, scoped via `extendModules` to the image builders only.

> NOTE (update, not contradiction): upsteam has already landed the module-closure half of the fix the repo comment waits for (disko PR #1116, 2025-09-01 — verified in master on 2026-10-17). The repo's pinned nixpkgs vmTools still requires `passthru.target` on the kernel value, which disko's aggregate still lacks — so the overlay remains necessary at this flake.lock; revisit after a `nix flake update` that moves both disko and nixpkgs forward.
