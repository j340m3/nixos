# NixOS/nixos-hardware — profiles, flake modules, raspberry-pi kernel migration

Status: current (researched 2026-10-17)

Upstream: https://github.com/NixOS/nixos-hardware (master). Repo input
`nixos-hardware.url = "github:NixOS/nixos-hardware/master"` (flake.nix:32,
no follows — brings its own nixpkgs; **does not matter for module
imports**, which stay on the consuming flake's nixpkgs). Locked rev
`60a6244` ≈ 2026-10-11 (flake.lock:550-568).

## Map: hosted profile → repo host

| Host | Import | Repo path |
|---|---|---|
| lenny | `nixosModules.lenovo-thinkpad-x230` | hosts/graphical/lenny/default.nix:21 |
| zurg | `nixosModules.lenovo-thinkpad-p51` | hosts/graphical/zurg/default.nix:13 |
| slinky | `nixosModules.raspberry-pi-4` (+4 oom-hardware subpaths) | hosts/graphical/slinky/default.nix:16 |
| rex, woody, sid, bootstrap* | none (generic/hardware-scan) | — |

Flake module names are defined in the upstream flake.nix
(`raspberry-pi-4 = import ./raspberry-pi/4` etc.); README explains
profile composition is plain module imports (thinkpad/p51 imports
`../.` thinkpad-common, cpu/kaby-lake, gpu/nvidia/{prime,maxwell}).

## ThinkPad P51 profile contents (zurg)

- `hardware.graphics.enable/enable32Bit` via `lib.mkDefault` — so zurg's
  explicit `enable32Bit = true` (zurg/gaming.nix:3) is redundant-but-safe.
- `hardware.enableAllFirmware = true` — "required to make wireless work".
- NVIDIA Prime busIds (intelBusId `PCI:0:2:0`, nvidiaBusId `PCI:1:0:0`);
  powerManagement + modesetting defaults gated on `prime.sync.enable`.
- GPU arch common module: `common/gpu/nvidia/maxwell` (Quadro M1200/M2200
  = Maxwell) — consistent with zurg/llm.nix's sm_52 / CUDA 12 override.
- `services.throttled.enable = true` (comment block in profile explains
  throttled-vs-thermald rationale).

## Raspberry Pi rework 2026 (slinky context)

- Commit `c8f766f` (2026-01-18): "raspberry-pi: move kernel and firmware
  from nixpkgs … gradual phasing out of `linux_rpi` in nixpkgs"
  (nixpkgs PR #477665). This is what slinky/default.nix:33-36's comment
  refers to: oom-hardware's kernel still builds from `linux_rpi4`, which
  nixpkgs dropped, so slinky `mkForce`s:
  `pkgs.linuxPackagesFor (pkgs.callPackage "${inputs.nixos-hardware}/raspberry-pi/common/kernel.nix" { rpiVersion = 4; })`
  — i.e. it switches oom-hardware's kernel source to nixos-hardware's
  pinned `linux-rpi` build. Upstream also exposes these kernels as
  `packages.aarch64-linux.rpi{2,3,4,5}-kernel` + hydraJobs.
- `raspberry-pi/4/default.nix` itself does the same kernel wiring via
  `mkDefault` (so slinky's `mkForce` is about oom-hardware's competing
  default, not nixos-hardware's).
- `hardware.raspberry-pi.configtxt` module renders `config.txt`
  (`settings.<section>.<key>`, lists repeat keys; `deviceTreeOverlays` for
  dtoverlay+dtparam pairs rendered after settings; set `mkDefault null`
  to drop a value). U-Boot always via `generic-extlinux-compatible`; new
  optional `hardware.raspberry-pi.firmware` install module.
- Known issue #1731 (Jan 2026): the python `apply-overlays` ("apply_overlays.py
  needs libfdt") broke against 25.11-era nixpkgs; workaround
  `hardware.raspberry-pi."4".apply-overlays-dtmerge.enable = true`. Note:
  slinky imports **oom-hardware's** `raspberry-pi/apply-overlays`, not
  nixos-hardware's, so breakage there would come from the fork, not
  upstream — but the symptom (device-tree-overlays.drv libfdt failure) is
  the same class.
- Issue #1946 (Jul 2026, open): plans to unify the two overlay paths
  (build-time `deviceTree.overlays` vs firmware `config.txt`) under
  firmware-only `configtxt.overlays`. Slinky currently uses *both*
  (hardware.deviceTree = build-time for cm4 dtb params; configtxt =
  firmware overlays), so this migration would touch it.
