# nixpkgs module state: steam/gamemode/gamescope, fprintd/PAM, ollama, hardware.graphics

Status: current (researched 2026-10-17); module sources read at nixpkgs
master (unstable) unless noted. Repo consumers: zurg only
(hosts/graphical/zurg/{gaming,llm,fingerprint}.nix).

## programs.steam (nixos/modules/programs/steam.nix)

- `programs.steam.enable = true` implies, via module config:
  `hardware.graphics.{enable,enable32Bit} = true` (also fixes
  glXChooseVisual #47932), `hardware.steam-hardware.enable = true`,
  pipewire/pulseaudio 32-bit support if those are enabled, and Steam +
  `steam-run` in systemPackages. zurg/gaming.nix:2-3 setting both
  graphics flags explicitly is therefore redundant (harmless).
- `programs.steam.gamescopeSession.enable` creates a `steam.desktop`
  wayland-session wired through `services.displayManager.sessionPackages`,
  options `args/env/steamArgs` (defaults: `-tenfoot -pipewire-dmabuf`).
- Options: `package` (recommended customisation point — extraPkgs is where
  FHS-visible libs go), `extraPackages`, `extraCompatPackages`,
  `protontricks.enable`, `extest.enable`,
  `remotePlay/dedicatedServer.openFirewall`.
- Gamescope caveats: nested `gamescope -- %command%` with
  `capSysNice = true` is still broken/inadvisable (issue #351516, last
  confirmed 2026-08; K900: "Do not use `capSysNice = true`"); #524488
  (merged 2026-05) removed the steam module's own bwrap setuid wrapper.
  zurg sets gamescopeSession but not capSysNice — correct side.
- **gamemode trap (affects zurg as written)**: gamemode.so is not inside
  Steam's FHS env, so `gamemoderun %command%` fails with
  `libgamemode.so: cannot open shared object file` unless bridged (issue
  #389142). Fix: `programs.steam.package = pkgs.steam.override {
  extraPkgs = pkgs: [ pkgs.gamemode ]; }`. zurg has
  `programs.gamemode.enable` and `programs.steam.enable` but no bridging
  (zurg/gaming.nix:14-21).

## services.fprintd + PAM (zurg/fingerprint.nix)

- Real options today: `services.fprintd.enable`,
  `services.fprintd.package` (needs `libfprint` override for some
  devices), `services.fprintd.tod.{enable,driver}` for touch OEM drivers
  (goodix, elan…); the 2016-ThinkPad vfs0090 tod driver is marked broken
  since 2025-04 (wiki Fingerprint scanner page). P51's P2200-class ( TPM
  fingerprint reader, vfs0090-family) falls under this caveat.
- Enabling fprintd wires `pam_fprintd.so` into `security.pam.services.*`
  (`fprintAuth`). Known reality (issues #171136 / #239770, both open into
  2026): PAM ordering can delay or effectively disable password auth
  (30 s timeout); common mitigations:
  `security.pam.services.login.fprintAuth = false`,
  and for KDE `security.pam.services.kde.fprintAuth = false` (fixed in
  plasma6 module PR #466094, 2025-11); GDM gets a separate
  `gdm-fingerprint` PAM service. New experimental
  `security.pam.services.*.rules.*.order` knobs exist (discourse thread,
  2025-06).
- Upstream is reworking this: open PR #533026 (2026-06) proposes
  `services.fprintd.defaultPamAuth`, and CVE-2024-37408 (fingerprint auth
  to sudo/su without user attention) motivated a plan for nixpkgs' PAM
  services to only enable fprintd on an attention-aware safe subset from
  NixOS 27.05. Until then: enabling fprintd system-wide auth is opt-in risk.
- zurg: `services.fprintd.enable = true` + `fprintd` in systemPackages
  (fingerprint.nix) on a GDM host — uses the gdm-fingerprint path; no
  `login.fprintAuth = false` mitigation set.

## services.ollama (nixos/modules/services/misc/ollama.nix)

- **Unstable/current (26.05+)**: `acceleration` is a *removed* option
  (`mkRemovedOptionModule` → "Set services.ollama.package to one of
  pkgs.ollama[,-vulkan,-rocm,-cuda,-cpu]"); `models` renamed →
  `modelsDir`. 25.11 still has the old shape — version-pin trap.
- Options: `package`, `user/group` (null → DynamicUser), `home`
  (/var/lib/ollama), `modelsDir`, `host`/`port` (127.0.0.1:11434 via
  `OLLAMA_HOST`), `rocmOverrideGfx` (HSA_OVERRIDE_GFX_VERSION),
  `environmentVariables` (only seen by the systemd service),
  `loadModels` (+ `syncModels`, creates `ollama-model-loader.service`),
  `openFirewall` (default false → localhost-only).
- Hardening: DynamicUser, ProtectSystem=strict, DeviceAllow includes
  nvidia char devices and `/dev/dxg` (WSL) — fine for GPU packages.
- zurg/llm.nix follows the current API:
  `package = pkgs.ollama-cuda.override { cudaArches = [ "52" ]; cudaPackages = pkgs.cudaPackages_12; }`
  (Maxwell Quadro M1200/M2200 in the P51; CUDA 13 dropped sm_52),
  `OLLAMA_NUM_PARALLEL = "1"` via environmentVariables, no
  openFirewall. + the CUDA substitute cache `cache.nixos-cuda.org` is
  enabled in the same file.

## hardware.graphics (nixos/modules/hardware/graphics.nix)

- Renamed from `hardware.opengl` in NixOS 24.11 (treewide commit
  `98cef4c`, 2024-06): `enable`, `enable32Bit` (ex `driSupport32Bit`),
  `package/package32`, `extraPackages/extraPackages32`. Old names still
  exist as mkRenamedOption warnings, `driSupport` was removed outright.
- `enable32Bit` asserts x86_64 + kernel ia32Emulation (caveat: zurg's
  zen kernel must not disable 32-bit emulation), and mounts
  `/run/opengl-driver[-32]` via tmpfiles.
