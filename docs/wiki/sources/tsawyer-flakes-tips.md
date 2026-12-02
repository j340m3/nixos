---
title: tsawyer87 — "Nix_flakes_tips" (shallow clones, @-patterns, specialArgs)
url: https://tsawyer87.github.io/posts/nix_flakes_tips/
kind: secondary
accessed: 2026-10-17
---

# tsawyer87 blog: Nix flakes tips (2025-05-14)

The blog post cited at `flake.nix:11` for the shallow-clone trick.

- **Shallow clone nixpkgs** — full git history usually unneeded:
  ```nix
  nixpkgs.url = "git+https://github.com/NixOS/nixpkgs?shallow=1&ref=nixos-unstable";
  ```
  Speeds up fetching. Author ran it for months; only reported rough edge:
  `nix-index-database` "not working well with the shallow clone".
- **`flake = false` inputs** for non-flake repos (his wallpaper repo;
  consumed as `inputs.wallpapers + "/file"`).
- **`@`-patterns**: `outputs = { self, nixpkgs, home-manager, ... } @ inputs:` —
  inputs explicitly named in the head can be used bare (`home-manager.nixosModules`);
  others must be reached via `inputs.<name>`; many docs assume no `@`-pattern.
- **`specialArgs` (nixosSystem) / `extraSpecialArgs` (home-manager)** = the
  way to pass flake-level data (username, host, `inputs`, custom constants)
  into every module; modules then just request the args they need.
- Also covers treefmt-nix-based `checks`/`formatter` and a devShell — same
  goals this repo implements via pre-commit-hooks.nix instead
  (`flake.nix:152-165, 200, 202-218`).
