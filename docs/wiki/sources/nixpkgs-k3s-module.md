current (researched 2026-10-17)

# Nixpkgs k3s module (`services.k3s`)

Read at the repo's flake-lock nixpkgs snapshot
(`flake.lock` → `nixpkgs` = nixos-unstable `ac6b2166e7a9375683b8e98f860f273222337b16`,
snapshot ≈ 2026-08-25); cross-checked against today's `nixos-unstable` channel
options.json. Upstream file moved: from `nixos/modules/services/cluster/k3s/default.nix`
to **`nixos/modules/services/cluster/rancher/default.nix` + `k3s.nix`** — the module is
now a generic `mkRancherModule` shared by k3s and rke2 (45 `services.k3s.*` options declared at
`rancher/default.nix`).

## Options the module actually provides

- `enable`, `role = "server" | "agent"`, `token` / `tokenFile`,
  `agentToken` / `agentTokenFile`, `serverAddr` (join an existing server),
  `configPath` (extra `--config` YAML file), `environmentFile`,
  `disable` (`--disable` list for packaged components), extraFlags,
  `clusterInit` (embedded **etcd** HA backend; default `false` = embedded **sqlite**),
  `disableAgent` (server-only mode), `extraKubeletConfig` / `extraKubeProxyConfig`,
  `gracefulNodeShutdown.*`, `images` (airgap container images), `node{Name,Label,Taint,IP,ExternalIP}`,
  `selinux`, `package`, and the deploy surfaces:
  - `manifests.<name>` — auto-deploying manifests symlinked via systemd-tmpfiles into
    `/var/lib/rancher/k3s/server/manifests` (server role only),
  - `autoDeployCharts.<name>` — Helm-chart deployments (fetchHelm builds the chart into a
    drv; HelmChart CR with targetNamespace/createNamespace/values/extraDeploy),
  - `charts` — static chart files.

`token` options carry an explicit upstream warning: tokens placed via option are
world-readable in the nix store; use `tokenFile` (loads via systemd `EnvironmentFile`).
Refs: `rancher/default.nix:429-462` (token warnings), `k3s.nix` (option overrides,
`docker` option removed upstream).

## Unit + service semantics

- Unit = `k3s.service`; container `systemd-tmpfiles.settings."10-k3s"` links
  manifests/images/charts. `environment.systemPackages = [ k3s.package ]` (module adds k3s to PATH itself).
- `Type = "notify"` for server, `"exec"` for agent; `Restart = "always"` `RestartSec = "5s"`,
  `KillMode = "process"`, `Delegate = yes`, `LimitNOFILE = 1048576`, `TasksMax = infinity`,
  `after/wants = [ firewall.service network-online.target ]` (`rancher/default.nix:863-920`).
- **No firewall options in the module anymore** — the fleet's `modules/k3s.nix` does its own
  (nebula iface only).
- k3s needs no NixOS daemon config; conflicts to note: `docker` option removed; on
  multi-server, `autoDeployCharts` content is *not* synced between nodes (module warning).

## Size / single-node verdict (upstream sizing)

docs.k3s.io `installation/requirements`: minimum **server = 2 cores / 2 GB RAM**, agent
1 core / 512 MB; etcd is I/O intensive (SSD recommended). A single-node `role = "server"` on
a laptop VM therefore burns ≥2 GB for a control plane even before workloads — the
"small edge box" niche is precisely where it is least cost-effective.

Used by this repo: `modules/k3s.nix` (see
`concepts/fleet-misc-services.md`) — only firewall + enable + `role = "server"` +
`--debug`; no manifests/charts/token anywhere, nothing else references k3s in the fleet.
