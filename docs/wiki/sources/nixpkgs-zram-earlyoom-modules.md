# nixpkgs zramSwap + earlyoom (+ systemd-oomd defaults)

Status: current (researched 2026-10-17)

Source: `nixpkgs-unstable` @ repo flake.lock rev
`ac6b2166e7a9375683b8e98f860f273222337b16`: `nixos/modules/config/zram.nix`,
`nixos/modules/services/system/earlyoom.nix`,
`nixos/modules/system/boot/systemd/oomd.nix`, all read from the local eval
copy. The repo-side tuning lives in `modules/common/zram.nix` /
`modules/common/mem.nix` (see concepts/host-baseline.md and
concepts/ram-footprint.md).

## zramSwap option surface (`config/zram.nix`)

- `enable` default false. `numDevices` removed (ardware-ephemeral-UUID note:
  zram as general-purpose block device no longer supports numDevices).
- `swapDevices` default 1 ("recommended is 1").
- `memoryPercent` default **50** (ints.positive) — **ceiling** fraction of RAM
  storable in zram, "doesn't define how much memory will be used".
- `memoryMax` default null (bytes); min(memoryPercent, memoryMax) wins.
- `priority` default **5** ("should be higher than disk swap so zram fills
  first" — matters when a real disk swapfile also exists, cf.
  hosts/headless/bootstrap swapDevices).
- `algorithm` default **"zstd"**; enum 842/lzo/lzo-rle/lz4/lz4hc/zstd (free str
  allowed). lz4 = fast/poor, zstd = both.
- `writebackDevice` default null — incompressible/idle pages written to this
  block device; assertion: writeback ⇒ swapDevices ≤ 1.
- Implementation: delegates to `services.zram-generator` (`zram-generator.conf`
  with `zram-size = "<pct> / 100 * ram"`, `compression-algorithm`,
  `swap-priority`, optional `writeback-device`).

## zram vs zswap vs userspace OOM (NixOS wiki, Swap)

- Pick **one** of zram/zswap: no disk swap → zram; disk swap → zswap
  (boot.zswap.* options, kernel-parameter based).
- Community consensus point (wiki): a userspace OOM killer (systemd-oomd) is
  *recommended alongside zram*, because zram is a hard-capacity RAM block
  device and the kernel OOM killer can trigger too late under heavy pressure →
  lockups. This is the exact failure mode `commonMem`'s earlyoom defends
  against (concepts/ram-footprint.md cross-references).
- **journald in zram**: zram writeback only supports block devices, not
  swapfiles, and logs stored on a volatile-swap backed space can be sacrificed
  by earlyoom/OOM before journald can flush — cf. the jessie 4G-tmpfs-root
  incident (concepts/disko-provisioning.md): small-RAM host + volatile-heavy
  tmpfs = the DoS shape earlyoom prefer-lists are built to shoot (kill
  the fat game/java process first, never sshd).

## earlyoom module (`services/system/earlyoom.nix`)

- Options: `freeMemThreshold` default 10 (%), `freeSwapThreshold` default
  **10**, `freeMemKillThreshold`/`freeSwapKillThreshold` default null ⇒
  **SIGKILL at half of the SIGTERM threshold** (earlyoom upstream semantics;
  the module passes `-m <pct>[,killpct] -s <pct>[,killpct]`).
- `reportInterval` default **3600** s (0 = off), `enableNotifications` default
  false (enables systembus-notify via D-Bus), `killHook` path option,
  `extraArgs` list appended verbatim — the intended channel for
  `--prefer`/`--avoid` regexes (module example literally shows
  `[ "-g" "--prefer" "(^|/)(java|chromium)$" ]`).
- Unit runs under `ProtectSystem = "strict"` (upstream README + module
  warning), scored-process reading is /proc-only; notifications are D-Bus, so
  sandbox is harmless for config without a killHook writing files.

## systemd-oomd defaults (`system/boot/systemd/oomd.nix`)

- `systemd.oomd.enable` default **true**, but `enableRootSlice`,
  `enableSystemSlice`, `enableUserSlices` all default **false** — with stock
  options zero `ManagedOOM*` slice policies get installed; oomd then does
  nothing at slice level. Fleet's `update.nix` keeps the `oomd.*` block
  commented out (so: oomd binary running, in-effect no-op) — the real
  pressure response is earlyoom + per-service MemoryMax.
- Pressure config upstream pattern (Fedora-derived comment in module):
  `ManagedOOMMemoryPressure = "kill"` + `ManagedOOMMemoryPressureLimit =
  "80%"` per slice.
