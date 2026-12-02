---
title: systemd.resource-control(5) — memory/CPU unit knobs
url: https://www.freedesktop.org/software/systemd/man/latest/systemd.resource-control.html
kind: primary
accessed: 2026-10-17
---

# systemd.resource-control(5) digest (systemd 262 page)

## Memory (the knobs that matter for small game servers)

- **`MemoryHigh=`** — the *main mechanism*: soft limit; processes may exceed it
  but are "heavily slowed down and memory is taken away aggressively".
  Percentage values = relative to installed RAM; `infinity` disables.
- **`MemoryMax=`** — hard limit; exceeding it invokes the **OOM killer inside
  the unit**. Man page: "use `MemoryHigh=` as the main control mechanism and
  `MemoryMax=` as the last line of defense."
- `MemoryMin=`/`MemoryLow=` — inverse knobs: protection during reclaim (Low is
  weaker; protection needs to be distributed across ancestors to be effective).
- **`MemorySwapMax=`** — absolute limit on the unit's swap usage
  (relevant when a game may grow into swap, as on jessie).
- `MemoryZSwapMax=`, `Startup*` variants (startup/shutdown phase vs runtime),
  `EffectiveMemoryMax/High=` report the most stringent inherited limit.

## CPU

- `CPUQuota=` (percentage, `cpu.max`), `CPUQuotaPeriodSec=`, `CPUWeight=`
  (1-10000, default 100; `"idle"` = only scheduled when siblings idle),
  `AllowedCPUs=` (cpuset). CPUQuota on a 1-core host idles the core when the
  service is quiet — the repo explicitly avoids it for the game and prefers
  niced competitors instead (`hosts/headless/jessie/default.nix:53-60`).

## Process/other

- `TasksMax=`, IO knobs (`IOWeight`, `*BandwidthMax`, `*IOPSMax`),
  `IPAddressAllow/Deny`, `SocketBindAllow/Deny`, `NFTSet=`.
- Note: `OOMScoreAdjust=` / `Nice=` / `RestartSec=` live in **systemd.exec(5)**
  (adjacent man page), set in NixOS via `serviceConfig`; positive
  `OOMScoreAdjust` = *more* likely to be OOM-killed first.
