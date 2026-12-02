---
title: cachix/git-hooks.nix (pre-commit-hooks.nix) — README
url: https://github.com/cachix/git-hooks.nix
kind: primary
accessed: 2026-10-17
---

# git-hooks.nix (formerly pre-commit-hooks.nix)

The `github:cachix/pre-commit-hooks.nix` input (`flake.nix:75-78`) now
redirects to **cachix/git-hooks.nix** ("Seamless integration of pre-commit
git hooks with Nix").

API used by this repo (`flake.nix:152-165, 216-217, 254`):

- `inputs.<hooks>.lib.${system}.run { src = ./.; hooks = { ... }; }`
  returns an attrset containing `enabledPackages` (the hook tool builds)
  and `shellHook`.
- Flakes pattern from the README: put the `.run` result in
  `checks.${system}.pre-commit` so `nix flake check` runs the hooks
  **sandboxed** (read-only FS, no network); wire `shellHook` +
  `enabledPackages` into `mkShell` so `nix develop` auto-installs hooks.
- Add `.pre-commit-config.yaml` to `.gitignore` — generated from Nix.
- Sandboxed `nix flake check` is a poor fit for auto-fixing format hooks
  (they can't modify files); prefer lint-only hooks there or run
  `nix develop -c pre-commit run -a`.
- Hook catalog includes the four this repo enables: `deadnix` (dead Nix
  bindings), `statix` (anti-pattern lints), `shellcheck`, `ruff` — plus
  `nixfmt`, `prek` support (alternative pre-commit implementation), custom
  hooks, `package`/`settings` overrides.
- Repo note: NixOS modules conventionally take unused args (`lib`,
  `config`), hence `deadnix.args = [ "--no-lambda-pattern-names" ]`
  (`flake.nix:157-160`).
- There is also a flake-parts module (`flake-module.nix`) exposing
  `git-hooks.hooks.*` options; this repo uses the raw `lib.run` form
  instead.
