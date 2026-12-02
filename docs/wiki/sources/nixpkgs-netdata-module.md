# Source: Netdata — nixpkgs module (parent-child streaming context)

`status: current (researched 2026-10-18)`

- Module: `nixos/modules/services/monitoring/netdata.nix`
  (raw.githubusercontent.com/NixOS/nixpkgs/nixos-unstable/...) — read in full.
- Consumer: `concepts/decentralized-monitoring.md`.

## Module options (concrete names)

`services.netdata`: `enable`, `package` (mkPackageOption `pkgs.netdata`),
`user`/`group` (default netdata), `configText` xor `config` (attrsOf attrs →
netdata.conf INI merge), `configDir` (attrs path→extra conf.d files, e.g.
`"health.d" = "/run/secrets/netdata/health.d"`), `python.{enable,
recommendedPythonPackages, extraPackages}` (pandas/numpy adds closure +
RAM), `extraPluginPaths`, `extraNdsudoPackages` (suid ndsudo — warns), 
`claimTokenFile` (register with **app.netdata.cloud** — hosted service),
`enableAnalyticsReporting` (default false, DO_NOT_TRACK=1),
`deadlineBeforeStopSec`.

## What the module does NOT do

- No parent/child streaming configuration: `stream.conf` (child→parent
  replication) must be hand-fed through `configDir` or `configText`. There is
  no option for "this host streams to X".
- Pulls in a large machinery set: security.wrappers for apps.plugin,
  debugfs.plugin, go.d.plugin, cgroup-network, perf, slabinfo,
  systemd-journal, ndsudo(suid); pam nofile limits; path with curl/gawk/
  iproute2/procps/python…
- Unknown netdata.conf keys in `config` are accepted (attrs freeform).

## Footprint / fit notes

- Upstream netdata prices itself on "per-second metrics on all cores" — on a
  1-core jessie the dbengine + collector overhead is the opposite of the
  profile (RAM order of ~100–150MB even for a child, more as parent with
  stream retention; **no official upstream number on a modern docs page was
  found in this research — treat as unverified and measure from
  `/proc` if ever deployed**).
- Health alerts → notifications go through `health_alarm_notify.conf`
  (alert services configured by editing that file — Telegram is supported
  upstream via a bot token entry), i.e. again per-tool channel config, not
  the repo's `notify-telegram@` unit.
- `claimTokenFile` is the demo path to the hosted cloud dashboard — rejected
  by the fleet constraints (no hosted anything).
