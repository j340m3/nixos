# Source: VictoriaMetrics (+vmalert/vmagent) — nixpkgs modules

`status: current (researched 2026-10-18)`

- Modules (raw.githubusercontent.com/NixOS/nixpkgs/nixos-unstable/...):
  - `nixos/modules/services/databases/victoriametrics.nix` (single-node VM) — read in full
  - `nixos/modules/services/monitoring/vmalert.nix` (instances submodule) — option names read
  - `nixos/modules/services/monitoring/vmagent.nix` — exists (not read in full)
- README: VictoriaMetrics master (`10→7x less RAM than Prometheus`
  benchmark claims).
- Consumers: `concepts/decentralized-monitoring.md`.

## services.victoriametrics (single-node)

`enable`, `package` (`pkgs.victoriametrics`), `listenAddress` (`:8428`), 
`stateDir` (`victoriametrics` → /var/lib/...), `retentionPeriod` (null ⇒
default), `basicAuthUsername`/`basicAuthPasswordFile` (LoadCredential), 
`prometheusConfig` (**freeform YAML: full promscrape config incl.
`scrape_configs` fulfilled here — VM does its own scraping**), 
`extraOptions`, `checkConfig` (dry-run `-promscrape.config` check, secrets
invisible to it, same amtool-like trap).

- DynamicUser, hardened unit, postStart curl-waits `/ping`.
- No built-in alerting: pair with `vmalert`.

## services.vmalert.instances.<name>

Options: `enable`, `settings` (**freeform YAML** — with typed submodule
entries): `datasource.url` (default `http://localhost:8428`),
`notifier.url`, `rule`, plus `rules` (list — alerting/recording rules
files). Evaluation+remotewrite against the datasource; notifier route to an
alertmanager or a plain receiver URL.

## services.vmagent (existence verified; full option set not read)

`services.vmagent.instances.<name>` — remote-write agent; used if one wants
"scrape anywhere, one store".

## Alerting/absence mechanics vs prometheus

- Need rules via vmalert + receivers via alertmanager (or x, webhooks) — this
  is the same shape as the prometheus path; VM changes the *storage* size,
  not the *watch-the-watcher* problem.
- Cluster version (`vmselect/vmstorage/vminsert`) exists upstream but there is
  **no nixpkgs module for the cluster version**; only single-node +
  separate vmalert/vmagent units. Not implied for a 6-host fleet.

## Footprint claims (README, marketing-adjacent)

- "7x less RAM than Prometheus" benchmark links; single Go binary, no
  deps. For this fleet (≈7 hosts × node_exporter) storage is a few MB/day — 
  prometheus' RAM cost would already be modest, so VM's advantage is
  marginal; the switch would break woody's existing grafana datasources +
  TSDB state for a small win.
