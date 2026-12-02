---
title: nix.dev — Flakes concept page
url: https://nix.dev/concepts/flakes.html
kind: primary
accessed: 2026-10-17
---

# nix.dev "Flakes" (concept page)

Official (NixOS Foundation documentation team) overview of flakes.

Key points:

- `flake.nix` declares `inputs` and `outputs` with a standard structure;
  **experimental** feature (requires Nix ≥ 2.4). `outputs` include built-in
  types (`packages`, `devShells`, `checks`, `nixosConfigurations`, ...)
  extendable for custom attrs.
- **`flake.lock` is created by Nix to pin dependencies** once any nix
  command runs; dependencies' own lock files are consulted too, which can
  yield *multiple or outdated versions of the same dep* — overridden with
  `inputs.<name>.inputs.<x>.follows` (canonical example:
  `home-manager.inputs.nixpkgs.follows = "nixpkgs"`).
- Flakes default to pure mode; flakes in a git repo **only see tracked
  (staged) files** — untracked files don't eval.
- Downsides listed: no parameters (explicit `system` everywhere), deps
  fetched eagerly, flakes-as-library needs `follows` for every recursive
  input so downstream can override.
- Alternatives: `npins`, `builtins.fetchTree`, `inputs.<name>.flake =
  false;` (non-flake input — the repo's `tinted-schemes`, `flake.nix:65-68`).
- **Since NixOS 26.05**, one or more NixOS configurations can be loaded from
  a single `system.nix` entrypoint (release-notes highlight) — a
  channel-flavored alternative to `nixosConfigurations`.
- History: RFC 49 withdrawn, merged regardless; still experimental; Lix and
  Determinate Systems have branched their own flakes feature sets.
- Mentions the "dendritic pattern" (all code spread across flake-like
  modules, flake-parts being the library that enables it) — the aspiration
  parked in this repo's ADR-0002.
