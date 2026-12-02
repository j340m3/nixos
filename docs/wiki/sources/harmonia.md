current (researched 2026-10-17)

# Harmonia (Nix binary cache, Rust) + its NixOS module

Two sources combined: **nixpkgs module** `nixos/modules/services/networking/harmonia.nix`
(read at the repo's lock `ac6b2166e7a9375683b8e98f860f273222337b16` and cross-checked on today's
`nixos-unstable` channel), and the upstream project **`nix-community/harmonia`**
(maintainer badge: Mic92; last push 2026-10-14; latest release **v3.3.0**, 2026-09-18).

## The module has been restructured into submodules

Old single-instance `services.harmonia.enable/signKeyPath/settings` was renamed to
`services.harmonia.cache.*` via `mkRenamedOptionModule` (module imports, so flat paths
keep working). Three feature areas now:

- **`services.harmonia.cache`**: `enable`, `signKeyPaths` (list; `signKeyPath` deprecated with
  a module warning), `settings` (freeform TOML). Defaults injected by the module as
  `mkDefault`: `bind = "[::]:5000"`, `workers = 4`, `max_connection_rate = 256`,
  `priority = 50`. Sign keys reach the service via `LoadCredential` → env var
  `SIGN_KEY_PATHS`.
- **`services.harmonia.gc`**: `harmonia-gc`, a faster GC wrapper (`deleteOlderThan`,
  `ensureFree`, `keepRecent`, `noVacuum`, `chunkSize`, `gcRootsDirs`); `automatic` +
  `dates` wire a timer; module warns never to combine with `nix.gc.automatic`.
- **`services.harmonia.daemon`**: a Nix **daemon-protocol** implementation
  (`harmonia-daemon.service`, socket `/run/harmonia-daemon/socket`, root, reads the store
  db directly).

## Key project facts (README, v3.x)

- Built-in TLS: set `settings` `tls_cert_path` / `tls_key_path` (PEM) and harmonia
  terminates TLS **on the configured bind port** — "when TLS is enabled, harmonia will
  only accept HTTPS connections on the configured port". This is the documented
  no-frontend-nginx pattern. Default band: `[::]:5000` (README default config; the module
  default keeps `priority = 50`, README's referenced default in TOML docs is 30).
- Sign keys: expose `sign_key_paths` TOML or `SIGN_KEY_PATHS` env; pairs from
  `nix-store --generate-binary-cache-key cache.example.com-1 /var/lib/secrets/harmonia.secret /var/lib/secrets/harmonia.pub`.
- Server hardening is strong in the module: socket activation (`harmonia.socket` binds;
  service gets `PrivateNetwork = true`, `RestrictAddressFamilies = ["AF_UNIX"]`,
  `IPAddressDeny = any`, `DynamicUser`, Type=notify, WatchdogSec, `LoadCredential` for
  sign keys). NixOS option `nix.settings.allowed-users = [ "harmonia" ]` lets the
  DynamicUser directly read `/nix/store` on behalf of real nix clients.
- Prometheus metrics on `/metrics` (`harmonia_http_requests_total`, latency histogram),
  bundled Grafana dashboard in-repo.
- A flake input variant exists (`inputs.harmonia.nixosModules.harmonia`, still using
  the *old* `services.harmonia-dev.*` prefix) for features newer than nixpkgs.

## Fleet usage summary

`modules/harmonia.nix` enables only the cache submodule, sign key from a manual
`/var/lib/secrets/harmonia.secret`, TLS from static wildcard files; substituter wiring
in `modules/common/update.nix:98-108`. Full wiring, port discrepancy and governance
gaps: `concepts/fleet-misc-services.md`.
