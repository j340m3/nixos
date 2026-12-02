status: current (researched 2026-10-17)

# NixOS flakes + module system, and how this repo plugs in

The one page on how `flake.nix` in this repo works end-to-end: inputs →
flake-parts → auto-discovered hosts → module system → eval checks.
Sources: [nixpkgs-flake-nixos-system](../sources/nixpkgs-flake-nixos-system.md),
[nixos-manual-modules](../sources/nixos-manual-modules.md),
[nix-dev-flakes](../sources/nix-dev-flakes.md),
[tsawyer-flakes-tips](../sources/tsawyer-flakes-tips.md),
[chaotic-nyx](../sources/chaotic-nyx.md),
[git-hooks-nix](../sources/git-hooks-nix.md),
[nix-release-cadence](../sources/nix-release-cadence.md), plus repo files cited inline.

## 1. Flakes: inputs, outputs, lockfile

A flake is `flake.nix` = `{ description; inputs; outputs }` plus a
generated `flake.lock` ([nix-dev-flakes]). Inputs are URLs
(`github:owner/repo/ref`, `git+https://...`); outputs a function over the
resolved inputs. `flake.lock` pins *revisions* per input; **a commit on a
tracked ref does NOT update the lock** — only `nix flake update` does
([nix-release-cadence]). This repo makes the lock *float* instead:
`flake.lock` is gitignored and rebuilds pass `--no-write-lock-file`
(ADR-0003, `docs/adr/0003-floating-lock-hourly-autoupgrade.md`), so each
hourly `system.autoUpgrade.flake = "github:j340m3/nixos"` rebuild
re-resolves `nixos-unstable` and friends fresh. Trade-off recorded there:
bit-reproducibility is gone, safety is delegated to atomic activation +
upgrade-health rollback (ADR-0007).

### follows chains

Default inputs resolve through the *dependency's own* lock, giving
multiple/outdated versions of the same dep — overridden with
`inputs.<x>.inputs.<y>.follows` ([nix-dev-flakes]). In this flake every
input but one follows the local `nixpkgs` (`flake.nix:17-77`):
`flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs"` (17), home-manager (20),
plasma-manager → also `inputs.home-manager.follows` (23-27), sops-nix (30),
disko (46), oom-hardware → also `nixos-hardware.follows` (52), comin,
stylix, affinity-nix, nix-minecraft, pre-commit-hooks (75-78). Exception:
`chaotic` deliberately has **no** follows — Nyx's cache only hits if its
packages are built against the same nixpkgs Nyx was built against
([chaotic-nyx]; `flake.nix:14`). Traps: `follows` collapses the dep's own
nixpkgs (versions like plasma-manager's home-manager dep must be
compatible); a flake consumed as a library must expose follows for all
recursive inputs or downstream can't pin ([nix-dev-flakes]).

### Shallow-clone input

`nixpkgs.url = "git+https://github.com/NixOS/nixpkgs?shallow=1&ref=nixos-unstable"`
(`flake.nix:12`) — skips the full nixpkgs git history (~faster fetches).
Pattern + caveat from [tsawyer-flakes-tips]: only known victim is
`nix-index-database`; full clones still useful for history debugging.

### Non-flake inputs

`inputs.<name>.flake = false` treats an input as a plain source tree —
`tinted-schemes` is used this way (`flake.nix:65-68`), consumed by stylix
([nix-dev-flakes] documents the idiom).

## 2. flake-parts (`mkFlake`)

`outputs = inputs@{ flake-parts, nixpkgs, home-manager, ... }:
flake-parts.lib.mkFlake { inherit inputs; } ({ self, ... }: { ... })`
(`flake.nix:85-93`). flake-parts = the module system applied to flake
outputs: a minimal mirror of the flake schema where `flake` = raw
system-agnostic outputs, `perSystem` = per-`system` submodules, gated by
`systems = [ "x86_64-linux" ]` (`flake.nix:112`; hercules-ci docs
[flake-parts](https://flake.parts/getting-started)). Inside `perSystem` you
get `pkgs`, `system`, `self'`, `inputs'` (per-system pruned) as module
args ([flake-parts options](https://flake.parts/options/flake-parts.html)).
ADR-0002: hosts/home live under `flake`, packages/checks/devShells/formatter
under `perSystem`; `systems` gates everything, aarch64 hosts still build
from `nixosConfigurations` (`docs/adr/0002-flake-parts-per-system-outputs.md`).

## 3. `nixosSystem` and the host registry

`nixpkgs.lib.nixosSystem` wraps `nixos/lib/eval-config.nix`, appends an
internal module pinning `nixpkgs.flake.source = self.outPath`, and passes
the rest through ([nixpkgs-flake-nixos-system]). Key inputs:
`modules` (list), `specialArgs` ("available in `imports` but can not be
extended or overridden by the modules"). The result is the full evaluation:
`config` options tree, `config.system.build.toplevel` (the bootable
system-derivation entry point), etc.

This repo's `mkHost` (`flake.nix:98-107`):

```nix
mkHost = base: host: { name = host;
  value = nixpkgs.lib.nixosSystem {
    specialArgs.inputs = inputs;
    specialArgs.constants = constants;   # import ./global/constants.nix
    modules = [ (base + "/${host}") ];
  }; };
```

- `specialArgs.constants` injects `global/constants.nix` (nebula mesh
  roster, lighthouses, `sshPort = 42069`, ygg facts, `builders`) into every
  module — hosts just take `{ inputs, constants, ... }:` (compare
  [tsawyer-flakes-tips] on specialArgs/extraSpecialArgs; home-manager uses
  `extraSpecialArgs = { inherit inputs; }` at `flake.nix:134`).
- Hosts auto-discovered (ADR-0001):
  `nixosConfigurations = builtins.listToAttrs (map mkHost ... )` over
  `builtins.attrNames (builtins.readDir ./hosts/graphical)` ++ same for
  `hosts/headless` (`flake.nix:118-121`). Adding a host = create a folder
  named after it (e.g. `hosts/headless/jessie/default.nix` with
  `networking.hostName = "jessie"`, importing `../../../modules/*`) — no
  flake edit. Risk (ADR-0001): any stray folder becomes a configuration.

## 4. Module system in one breath

Module = function `{ config, pkgs, lib, ... }:` returning
`{ imports; options; config; }` ([nixos-manual-modules]). Semantics:

- **Options** declared with `lib.mkOption { type; default; }` /
  `mkEnableOption`; types (`types.bool`, `types.listOf`,
  `types.attrsOf (types.submodule ...)`) validate and drive *merge*
  semantics: lists concatenate, attrsets merge recursively, scalars
  conflict unless prioritized.
- **Merging**: all definitions for an option are collected across the
  (transitively imported) module tree and resolved. `mkMerge [ ... ]`
  composes several definition trees inside one module; `mkIf cond { ... }`
  makes definitions conditional (content is marked, not dropped — it can
  still merge, so `mkIf` around a default participates only when true).
- **Priorities** ([nixos-manual-modules], lib/modules.nix): plain
  definitions = priority 100, `mkDefault` = 1000, `mkOptionDefault`
  (declaration default) = 1500, `mkImageMediaOverride` = 60, `mkForce` = 50,
  `mkVMOverride` = 10 — **lower number wins**; equal priorities conflict.
  So a host's plain assignment beats a module's `mkDefault`, and only
  `mkForce` (or lower) beats an image/profile override. Repo usage:
  `nix.settings.max-jobs = lib.mkForce 1`
  (`hosts/headless/jessie/default.nix:59`), commented
  `system.autoUpgrade.dates = lib.mkForce "daily"` (line 37).
- **Imports vs `import`**: `imports` is module-composition (recursive
  evaluation), not the builtin; nixpkgs ships ~everything via
  `module-list.nix` already ([nixos-manual-modules]).

## 5. Outputs this repo actually produces

- `flake.nixosConfigurations` — auto-discovered, above.
- `flake.homeConfigurations.jeromeb` —
  `home-manager.lib.homeManagerConfiguration { pkgs = import nixpkgs { system = "x86_64-linux"; config.permittedInsecurePackages = [ "radicle-node-1.10.3" ]; }; extraSpecialArgs; modules = [ ./home ]; }`
  (`flake.nix:126-139`).
- `perSystem.packages.image` / `image-impermanent` —
  `(self.nixosConfigurations.${host}.extendModules { modules = [ diskoImageCompat ]; }).config.system.build.diskoImages`
  (`flake.nix:168-198`). `extendModules` is the module-system's
  "re-evaluate with more modules" hook; `diskoImageCompat` overrides
  nixpkgs' `aggregateModules` to add a `passthru.target = "bzImage"`
  (kernel attr) that newer nixpkgs requires and disko doesn't yet set
  (`flake.nix:170-188`) — the classic `overrideAttrs`+overlay escape hatch.
- `perSystem.formatter = pkgs.nixfmt` (`flake.nix:200`).
- `perSystem.devShells.default` — mkShell with age/deadnix/jq/just/nixfmt/
  nixos-rebuild/shellcheck/sops/statix/python3+pyyaml, plus
  `preCommit.enabledPackages` and `inherit (preCommit) shellHook` so
  `nix develop` installs the git hooks (`flake.nix:202-218`).

## 6. Checks: eval-only per host, pre-commit, asserts

Per ADR-0010 (`docs/adr/0010-eval-only-per-host-checks.md`), the fast CI
gate evaluates rather than builds every host:

- **Eval check** (`flake.nix:226-233`):
  `evalCheck name cfg = pkgs.runCommand "eval-${name}" {} ''echo ${builtins.unsafeDiscardStringContext cfg.config.system.build.toplevel.drvPath} > "$out"''`
  — reading `.drvPath` forces full evaluation; the resulting string's
  string-context would drag the whole toplevel into the build closure, so
  `unsafeDiscardStringContext` strips it and the check builds in
  milliseconds while failing if eval breaks. Filtering
  `native = lib.filterAttrs (_: cfg: cfg.config.nixpkgs.hostPlatform.system == system)`
  skips foreign-system hosts (the aarch64 uConsole).
- **Assert-based behavior check** (`flake.nix:235-249`): reads
  `mrpotatohead`/`lenny` configs *as values* —
  `assert enabled.systemd.services ? nixos-upgrade-health;`,
  `lib.hasInfix "--on-active=${...settleDelay}" ...script` — proving the
  upgrade-health module's contracts, then `runCommand ... "touch $out"`.
- **pre-commit check** (`flake.nix:152-165, 254`):
  `inputs.pre-commit-hooks.lib.${system}.run { src = ./.; hooks = { deadnix = { enable = true; args = [ "--no-lambda-pattern-names" ]; }; statix.enable = true; shellcheck.enable = true; ruff.enable = true; }; }`
  exposed as `checks.pre-commit` ([git-hooks-nix]; `nix flake check` runs it
  sandboxed; `--no-lambda-pattern-names` because NixOS modules
  conventionally take unused `lib`/`config` args).
- Run via `nix build .#checks.x86_64-linux.<host>` / `nix flake check` /
  `just check` (the Justfile equivalent eval loop; ADR-0010 notes the two
  implementations coexist, unification is open).

## 7. Upstream versions (2026-10-17)

- Current stable: **26.05 "Yarara"** (2026-05-30); **25.11 is unmaintained**
  (infra `channels.nix`); unstable rolls toward **26.11 "Zokor"**
  (26.11-pre; release-manager thread 2026-10-12) [nix-release-cadence].
  This repo tracks `nixos-unstable` (26.11 line) via `flake.nix:12`.
  > CONTRADICTION: earlier task notes assumed stable=25.11/unstable=26.11 —
  > infra `channels.nix` + nixos.org release blog say stable is now 26.05
  > and 25.11 is unmaintained. The floating-lock design (ADR-0003) makes
  > this moot for hosts.
- Flakes remain an experimental-but-de-facto-standard extension; NixOS 26.05
  added a non-flake `system.nix` entrypoint alternative [nix-dev-flakes].

## Traps

- **Unpinned inputs vs lockfile**: committing a `flake.lock` pins revisions
  regardless of ref; this repo's gitignored lock + `--no-write-lock-file`
  means nothing is pinned between rebuilds (ADR-0003) — bit-reproducibility
  is sacrificed by design; pin one-off deps instead (e.g. `opencode-dev`
  pinned rev because newer revs have a broken bun build, `flake.nix:34-35`).
- **`follows` chains collapse**: one `follows` to a top-level `nixpkgs`
  drops the dependency's own nixpkgs entirely — cache-hostile for chaotic
  ([chaotic-nyx]), version-fragile elsewhere (plasma-manager's
  home-manager is dragged to *this repo's* home-manager, `flake.nix:26`).
- **Shallow clone note**: `?shallow=1` breaks tools needing history
  (`nix-index-database` [tsawyer-flakes-tips]); `git+https` fetches respect
  `ref=` but can't see unpushed local commits — GitHub push is the deploy
  gate (ADR-0003).
- **`unsafeDiscardStringContext` in the eval check**: `.drvPath` is a
  string whose *context* (referenced store paths) forces the toplevel into
  the check's closure — discard it to keep the check eval-only
  (`flake.nix:229`); the standard trick, invisible unless you know why
  `runCommand` would otherwise build everything.
- **Flakes only see git-tracked files**: a new host folder that isn't
  `git add`-ed silently doesn't exist to the flake ([nix-dev-flakes]).
- **Cache-dependent packages violate update independence**: cachyos
  kernels only exist in `cache.chaotic.cx` — headless hosts were stripped
  back to stock kernels (ADR-0000 amendment 2026-10-16), `chaotic` overlay
  now imported per-host (rex/lenny/woody) instead of globally.
