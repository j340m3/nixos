# NixOS-WSL (nix-community/NixOS-WSL)

Status: current (researched 2026-10-17)

Upstream: https://github.com/nix-community/NixOS-WSL (main branch tracks
nixos-unstable since 2505.7.0); docs at
https://nix-community.github.io/NixOS-WSL. Repo input:
`nixos-wsl.url = "github:nix-community/NixOS-WSL/main"` (flake.nix:73,
**no follows** — it pins its own nixpkgs; locked to rev `72c92b11`
≈ 2026-09-11, flake.lock:569-588). Consumed only by `sid`
(hosts/graphical/sid/default.nix:13).

## Options actually set in the repo

- `wsl.enable = true`, `wsl.defaultUser = "nixos"`,
  `wsl.useWindowsDriver = true` (sid/default.nix:24-26).
- `wsl.useWindowsDriver` adds the WSL GPU driver *library package*
  (`wslLib`, symlinks into `/usr/lib/wsl/lib`: libcuda.so, libdxcore.so,
  nvidia-smi, …) to `hardware.graphics.extraPackages`
  (modules/wsl-distro.nix). The alternative `wslConf.automount.ldconfig`
  route "does not work with NixOS" — documented on the options page, which
  is why `useWindowsDriver` exists.
- `wsl.wslConf` freeform: `boot.systemd = true` default; `user.default`
  follows `wsl.defaultUser` (native/systemd/default.nix).
- `wsl.docker-desktop.enable` (renamed from `wsl.docker`, modules/default.nix)
  exists for Windows Docker Desktop integration; **sid does not set it**.

## Init / kernel reality 2026

- Native systemd is the **only** init (legacy syschdemd removed in
  2411.6.0; wsl-conf warns on `boot.systemd = false`).
- NixOS-WSL disables the whole NixOS kernel/initrd/boot path
  (`boot.kernel.enable = false`, `loader.grub.enable = false`), the
  console, and systemd-oomd (no PSI in the WSL kernel). **udev is
  disabled by default** (adds 300 MB+ of firmware deps; enable it for
  usbip). Firewall is disabled (Windows owns the network).
- Releases now have branches per NixOS release; `2605.7.2 "Yearning
  Yarara"` (2026-06) targets NixOS 26.05. CI/release gained aarch64
  support (#990).

## NVIDIA / CUDA in WSL 2026

- NVIDIA's CUDA-on-WSL guide: install **only** the Windows driver; never
  install a Linux display driver inside the distro; WSL 2 GPU accel needs
  Pascal or newer ("Maxwell GPU is not supported", CUDA_on_WSL_User_Guide,
  ch. 4/5).
- Passthrough works: `docker run --device nvidia.com/gpu=all --`
  with CDI. Community-verified recipe (NixOS-WSL discussion #487 +
  issue #578): `hardware.nvidia-container-toolkit.enable = true`,
  `mount-nvidia-executables = false` (the toolkit-generated CDI ships
  broken executables on WSL), then generate your own spec
  `nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml` and point
  Docker at it (`daemon.settings = { features.cdi = true; cdi-spec-dirs
  = [ "/etc/cdi" ]; }`). The reason for manual generation: `nvidia-ctk`
  fails to initialise dxcore on WSL/NixOS unless `wsl.useWindowsDriver`
  or `LD_LIBRARY_PATH=/usr/lib/wsl/lib` is set (toolkit issue #452).
- nvidia-container-toolkit v1.20.0 (2026-08) further improved WSL2 CDI
  discovery (pulls extra `.so/.bin/.dll` from the Windows driver store,
  release notes). docker compose needs `driver: cdi`-style reservations.
- Sid's nvidia.nix implements exactly this recipe (see
  concepts/hardware-edge-stack.md for the wired readout).
