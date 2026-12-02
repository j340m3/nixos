# Hardware & edge stack (sid/slinky/zurg/lenny/rex/woody)

Status: current (researched 2026-10-17)

How the quirky/edge hosts get their hardware wiring, and what upstream
state they sit on. Inputs live at flake.nix:32 (nixos-hardware),
49-53 (oom-hardware, with `nixpkgs`+`nixos-hardware` follows), 73
(nixos-wsl, no follows), 35 (opencode-dev, pinned rev for broken bun).
Input follows mechanics: concepts/nixos-flakes-module-system.md.

## Profile → host map

| Host | Hardware input | Why |
|---|---|---|
| `lenny` | `nixos-hardware.nixosModules.lenovo-thinkpad-x230` | ThinkPad X230 (lenny/default.nix:21) |
| `zurg` | `nixos-hardware.nixosModules.lenovo-thinkpad-p51` | ThinkPad P51 (zurg/default.nix:13) |
| `slinky` | `nixos-hardware.nixosModules.raspberry-pi-4` + 4 oom-hardware subpaths | uConsole CM4 (slinky/default.nix:16-22, HOSTS.md:38-39) |
| `sid` | `nixos-wsl.nixosModules.default` | NixOS-WSL (sid/default.nix:13) |
| `rex` | none | VM: `virtualboxGuestAdditions` kernel module, cachyos-lto kernel (rex/default.nix:37-38) |
| `woody` | none | homeserver, cachyos-lto kernel + `services.scx` (woody/default.nix:61-62) |

Pins (flake.lock): oom-hardware `c65c261` ≈ 2025-09-02,
nixos-wsl `72c92b1` ≈ 2026-09-11, nixos-hardware `60a6244` ≈ 2026-10-11.

## sid — NixOS-WSL gaming/CUDA distro

- Options used: `wsl.enable`, `wsl.defaultUser = "nixos"`,
  `wsl.useWindowsDriver = true` (sid/default.nix:24-26). Native systemd
  is the only init upstream (sources/nixos-wsl.md); no
  `wsl.docker-desktop.enable`.
- NVIDIA model (sources/nixos-wsl.md): Windows driver owns the GPU;
  Linux side only consumes `/usr/lib/wsl/lib` (wslLib via
  useWindowsDriver; never install a Linux display driver in WSL —
  NVIDIA CUDA-on-WSL guide). sid/nvidia.nix adds session vars
  `LD_LIBRARY_PATH = [ "/usr/lib/wsl/lib" "${pkgs.linuxPackages.nvidia_x11}/lib" ... ]`
  and `MESA_D3D12_DEFAULT_ADAPTER_NAME = "Nvidia"`
  (nvidia.nix:9-14).
- Container GPU (nvidia.nix:17-36) reproduces the community-verified CDI
  recipe (NixOS-WSL #487/#578): `hardware.nvidia-container-toolkit =
  { enable; mount-nvidia-executables = false; }`, a
  `nvidia-cdi-generator.service` running
  `nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml`, and Docker
  daemon `features.cdi` + `cdi-spec-dirs = [ "/etc/cdi" ]`.
- `> CONTRADICTION (RESOLVED 2026-10-18):` the docker daemon block
  (nvidia.nix:33-36) configured a docker **daemon** that the host never
  enables: no `virtualisation.docker.enable` and no
  `wsl.docker-desktop.enable` in the sid host, and every other working
  example (NixOS-WSL discussion #487, issue #578) pairs CDI settings with
  one of the two. As written the block was inert. Fixed by deleting the
  `virtualisation.docker` stanza (nvidia-cdi-generator + container-toolkit
  stay for a future `docker.enable`); sid toplevel re-evals clean, docker
  still false.
- `services.xserver.videoDrivers = [ "nvidia" ]` + `hardware.nvidia.open
  = true` (nvidia.nix:2-3): xserver is effectively unused under WSLg, and
  the nvidia kernel module cannot load in the WSL kernel (upstream
  disables `boot.kernel`), but keeping the stack means WSLg/Mesa picks the
  Windows GPU while CUDA tooling still resolves libraries. See
  sources/nixos-wsl.md for the `automount.ldconfig` "does not work with
  NixOS" note that justifies useWindowsDriver.

## slinky — ClockworkPi uConsole (CM4, aarch64)

- triple-stack composition: nixos-hardware `raspberry-pi-4` + oom-hardware
  subpaths (kernel/overlays/apply-overlays/module-4g) + a host-level
  `uConsole.nix` (sources/oom-hardware.md for what each layer is).
  oom-hardware's uconsole module is imported **in pieces** because its
  top-level module still sets `hardware.raspberry-pi.4.dwc2`, removed by
  nixos-hardware (slinky/default.nix:17-18); the modern equivalent
  (`configtxt` dwc2 overlay) is done in uConsole.nix:53-62.
- Kernel override is the load-bearing line (slinky/default.nix:33-38):
  oom-hardware builds its kernel from `linux_rpi4`, which nixpkgs
  dropped, so `boot.kernelPackages` is `mkForce`d to
  `linuxPackagesFor (callPackage "${inputs.nixos-hardware}/raspberry-pi/common/kernel.nix" { rpiVersion = 4; })`
  — sources/nixos-hardware.md documents the upstream nixpkgs→nixos-hardware
  kernel migration that exact callPackage path belongs to.
- DT/console specifics: `makeModulesClosure … allowMissing = true` overlay
  (uConsole.nix:2-6), `hardware.deviceTree.filter = "bcm2711-rpi-cm4.dtb"`
  with overlaysParams (cpu-revision `cm4-8`, audremap `pins_12_13`,
  vc4-kms-v3d `cma-384 nohdmi1`), the uConsole device-tree toggles under
  `hardware.raspberry-pi."4".overlays` (cpi-uconsole on, spi4/i2c1 off),
  serial console kernelParams (uConsole.nix:23-51).
- Bootstrap reality: **no image builder for slinky** — the flake's
  disko image outputs are x86_64 bootstrap hosts only (flake.nix:110-112
  + concepts/disko-provisioning.md), and CI skips non-native eval:
  `checks` filters on `cfg.config.nixpkgs.hostPlatform.system == system`
  (flake.nix:224-233, comment "Foreign-system hosts (e.g. the aarch64
  uConsole) are skipped"). So slinky has no CI eval coverage and boots
  from a flashed SD (ext4 root by hardcoded UUID, vfat
  `/boot/firmware` — slinky/hardware-configuration.nix:21-35).
- Compilation: `nix.max-jobs = 1; cores = 1; nix.distributedBuilds =
  true` + one ssh-ng builder `builder-local` declaring
  `systems = [ x86_64-linux aarch64-linux ]` (slinky/default.nix:243-267)
  — the kernel actually gets built on an x86_64 machine; prerequisites
  from sources/nix-manual-distributed-builds.md. Substituters try the
  community `cache-nix.project2.xyz/uconsole` first (local.nix:12-23).
- `local.nix` is optional at eval time
  (`builtins.pathExists ./local.nix`, slinky/default.nix:31) and holds
  the machine-specific bits: wifi, openssh, user `j340m3`
  (initialPassword "1234" — placeholder-grade, not sops-managed).

## zurg — ThinkPad P51: gaming, LLM, fingerprint

- **Gaming** (gaming.nix): NVIDIA legacy driver
  `hardware.nvidia.package = config.boot.kernelPackages.nvidiaPackages.legacy_580`
  on `linuxPackages_zen` (default.nix:164) with modesetting enabled —
  580 is the Maxwell/Pascal-class branch matching the profile's maxwell
  common module. steam+gamescopeSession+gamemode enabled; the gamemode↔steam
  FHS gap (#389142) means `programs.steam.package` needs
  `extraPkgs = [ gamemode ]` for `gamemoderun %command%` to work — not set
  today (sources/nixpkgs-steam-fprintd-ollama.md).
- **LLM** (llm.nix): ollama-cuda pinned to `cudaArches = ["52"]` +
  `cudaPackages_12` (CUDA 13 dropped Maxwell), `OLLAMA_NUM_PARALLEL=1`,
  `nixos-cuda.org` cache, opencode from `inputs.opencode-dev` plus
  nixpkgs' opencode/`opencode-desktop`. Current module shape matches
  unstable (acceleration removed, modelsDir rename) — zurg is already on
  the new API (sources/nixpkgs-steam-fprintd-ollama.md).
- **Fingerprint** (fingerprint.nix): plain `services.fprintd.enable`;
  PAM behaviour risk documented in sources/nixpkgs-steam-fprintd-ollama.md
  (#171136 password-delay, vfs0090-family reader caveat, CVE-2024-37408 +
  planned `defaultPamAuth` rework). GDM is the login path, so the
  gdm-fingerprint service is what matters; no `login.fprintAuth = false`
  mitigation present.
- DE/theming: GNOME + GDM, stylix module, zen kernel, sleeping targets
  disabled (default.nix:77-78, 166-169), mirrored grub boots on two ESPs
  + swraid (default.nix:35-55).

## wifi basics

`modules/wifi.nix` = NetworkManager `ensureProfiles` with sops-fed
`environmentFiles` and two profiles ("phone", "home") — the canonical
desktop-secrets pattern; imported by slinky, lenny, woody only
(sources/nixos-wifi-backends.md). Upstream guidance behind it:
NM for desktops, `networking.wireless` (wpa_supplicant) for fixed-network
headless, iwd always mutually exclusive with one of the two.

## Traps (short list)

- `services.ollama.acceleration` → error on unstable; use `package =
  pkgs.ollama-cuda/...`; `services.ollama.models` → `modelsDir`.
- Flakes: nixos-wsl input has no follows (own nixpkgs) — module imports
  still evaluate against the host nixpkgs, so URL choice mainly affects
  update hygiene; oom-hardware without the two `follows` would drag a
  second nixos-hardware in.
- Games: don't set `programs.gamescope.capSysNice = true` for nested
  gamescope-in-steam (broken through 2026-08); do bridge gamemode into
  steam via `programs.steam.package`.
- Raspberry Pi: `hardware.deviceTree.overlays` (build-time) vs
  `configtxt.deviceTreeOverlays` (firmware) are two different overlay
  paths; slinky deliberately sets
  `boot.loader.generic-extlinux-compatible.useGenerationDeviceTree =
  false` so the firmware-applied DTs win (uConsole.nix:54,
  sources/nixos-hardware.md).
