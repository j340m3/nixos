current (researched 2026-10-17)

# Radicle: seed node, packaging and the 2026 insecure period

Sources: nixpkgs `nixos/modules/services/misc/radicle.nix` (read at the repo lock
`ac6b2166e7a9375683b8e98f860f273222337b16`; options cross-checked on the `nixos-unstable`
channel snapshot), the nixpkgs package `pkgs/by-name/ra/radicle-node/package.nix`, and
radicle's own disclosure page.

## Package facts

- `radicle-node` is fetched **from Radicle itself** (dogfooded repo hosting):
  `fetchFromRadicle { seed = "seed.radicle.dev"; repo = "z3gqcJUoA1n9HaHKufZs5FCSGazv5"; tag = "releases/<version>"; }`.
- Version timeline (nixpkgs commits): 1.10.1 → 2026-08-12, 1.10.2 → 2026-08-28,
  1.10.3 → 2026-09-08, **marked insecure 2026-09-24** (commit `c082683d1`), style cleanups
  after. Repo's lock (≈2026-08-25) has **1.10.1 without the marker**.

> CONTRADICTION: the repo has three identical `permittedInsecurePackages = [ "radicle-node-1.10.3" ]`
> entries (`flake.nix:130-132`, `modules/common/default.nix:21-23`, `home/default.nix:19-21`)
> with comments dating the reason as "unencrypted node traffic". At the current lock
> (radicle-node 1.10.1, no `knownVulnerabilities` marker) these permits are dormant; they
> become load-bearing on the next flake-lock bump past 2026-09-24. The version string is
> already correct for the future state, so no fix needed — just don't let anyone "clean
> up" the permits before bumping updates.

The actual upstream reason (nixpkgs `knownVulnerabilities`): *"Private repositories are
insecure: traffic between nodes is not encrypted and not authenticated"* — disclosed by
radicle on 2026-09-23 (radicle.dev blog post "disclosure of vulnerability in network
protocol"). So: pre-release-grade trust model, not a temporary build failure.

## The NixOS module (`services.radicle`)

- State: `/var/lib/radicle` (`StateDirectory`, system user `radicle`, `RAD_HOME`/`HOME`
  env). Config JSON rendered from `services.radicle.settings` (freeform) and bind-mounted
  read-only; `checkConfig` (default true) runs `rad config` against it at build time.
- Keys: `publicKey` (required, inline string or path, bind-mounted to
  `/var/lib/radicle/keys/radicle.pub`); `privateKey` (null → expects systemd credential
  `dev.radicle.node.secret` via `ImportCredential`; path → `LoadCredential` into
  `/run/credentials/radicle-node.service/…`). The fleet's sops path rides the
  `LoadCredential` branch: `modules/radicle-seed.nix:10` + `sops.secrets."radicle/private"`.
- Units: **`radicle-node.service`** (`--force --listen [::]:8776`, port default **8776**,
  Restart on-failure/30s, full systemd hardening + apparmor-style `confinement` jails) and
  **`radicle-httpd.service`** (gateway on `127.0.0.1:8080`, Restart 10s). Both ride the
  pki CA-bundle bind and `gitMinimal` path.
- `node.openFirewall` (default false) opens the node port as a plain TCP allowlist; the
  module separately installs `rad-system` (a `rad` wrapper nsentering the
  radicle-node.service namespaces with its user/group) for root-side admin.
- `httpd.nginx.<vhost>`: full vhost submodule; if set, the module defaults
  `forceSSL`/`enableACME` and pushes `settings.node.alias = serverName` and
  `node.externalAddresses = [ "${serverName}:${listenPort}" ]` into the seed's config —
  that is how the seed advertises itself.

## Who talks to the seed here

- In-fleet clients: `radicle-desktop` + `radicle-node` in jeromeb's home profile
  (`home/default.nix:37-38`); public web UI at radicle.kauderwels.ch (jessie).
- Seed's own set: the pinned-repos list is all commented out (`modules/radicle-seed.nix:18-24`,
  formerly fedimint seeds) → the seed currently pins **nothing**; what it serves follows
  whatever repositories the owner previously synced into `/var/lib/radicle` on jessie.
