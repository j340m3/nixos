# Concept: Rollout automation — autoUpgrade, upgrade-health, distributed builds

`status: current (researched 2026-10-17)`

Sources: `sources/nixpkgs-autoupgrade-module.md`, `sources/nixpkgs-system-switch.md`,
`sources/nix-manual-distributed-builds.md`, `sources/nixos-rebuild-ng.md`;
repo: `modules/common/update.nix`, `modules/common/upgradeHealth.nix`,
`modules/common/distributed-builds.nix`, `modules/remote-builder.nix`,
`global/constants.nix`, ADR-0000/0003/0007/0010.

## Hourly autoUpgrade (`modules/common/update.nix`)

Delivery model (ADR-0003): push-to-GitHub is the deploy gate; hosts poll hourly.

- `system.autoUpgrade.enable` (unless `useComin`), `flake = "github:j340m3/nixos"`,
  `dates = "*-*-* 0/1:45:00"` (hourly at :45), `randomizedDelaySec = "25min"`,
  `persistent` (default true), `allowReboot = true` (fleet's own option defaults
  true), `rebootWindow = { lower = "22:00"; upper = "08:00"; }`, flags
  `[ "--no-write-lock-file" ]`.
- Floating lock: `flake.lock` is gitignored; `--no-write-lock-file` makes each
  rebuild re-resolve inputs fresh (upstream auto-adds `--refresh --flake <uri>` for
  flake configs; the `system.autoUpgrade.upgrade` flag is a no-op without channels
  configured — `sources/nixpkgs-autoupgrade-module.md`).
- Upstream kernel-change logic (allowReboot branch): non-kernel differences apply
  via `switch` at any hour; kernel/initrd/module changes only via `shutdown -r +1`
  inside 22:00–08:00 — outside the window the switch is **skipped too**.
- Failure alerting: `systemd.services.nixos-upgrade.onFailure =
  ["notify-telegram@%i.service"]` posting via the `notify-telegram@` template unit.
- Companion GC: hourly `nix.gc.automatic` at :15, `--delete-older-than 7d`;
  `min-free = 2G` / `max-free = 3G` headroom so a rebuild can stage a new closure
  beside the old one (`update.nix:116-119`).

Comin (`inputs.comin.nixosModules.comin`, `services.comin.*`) is the parked
gitops alternative, off by default (`useComin`).

## Upgrade-health auto-rollback (`modules/common/upgradeHealth.nix`, ADR-0007)

Opt-in (`upgradeHealth.enable`), enabled on headless `mrpotatohead`, `buzz`,
`pricklepants`, `jessie`. Contract: catches *successful builds with broken
activation* — a failed eval/build never damages the running system (STC atomicity),
so no other mechanism was needed for that half.

- Units: `nixos-upgrade-health` (oneshot; the check) and
  `nixos-upgrade-health-schedule` (oneshot wanted by `multi-user.target`; arms a
  transient timer: `systemd-run --on-active=${upgradeHealth.settleDelay}
  --timer-property=AccuracySec=1s systemctl start nixos-upgrade-health.service`).
  Triggers: boot (scheduler from `multi-user.target`) **and**
  `nixos-upgrade.onSuccess` — the upgrade window. The delay lives in the
  *scheduler*, not the health unit: a blocking preStart on `multi-user.target`
  once stalled every interactive rebuild for `settleDelay` (observed on
  `pricklepants`; comment `upgradeHealth.nix:30-37`).
- Script: `systemctl --failed --plain --no-legend`, filtered with `gnugrep`
  (excluding `nixos-upgrade-health.service`, `notify-telegram@*`,
  `nixos-upgrade.service`, `nixos-rebuild-switch-to-configuration.service`; coreutils
  has no `grep` — gnugrep needed or the check silently sees an empty list).
  Healthy → clear guard, exit 0. Broken → `notify-telegram@<unit>`, compare the
  failed-unit list against guard file
  `/var/lib/nixos-upgrade-health/rolled-back-from`, write guard, then
   `nixos-rebuild --rollback switch` + `systemctl reboot` (positional-verb
- Guard is keyed on the **failed-unit set**, not the generation: hourly autoUpgrade
  mints a new link every hour even when unchanged, so a generation key would loop
  rollback+reboot forever. One rollback per distinct failure; clears when healthy.
- Prerequisites: `boot.loader.grub.configurationLimit >= 2`; guard needs persistent
  `/var/lib` (excluded on `bootstrap-impermanent` tmpfs root); rollback ignores the
  reboot window on purpose (repair, not upgrade).
- History: the destructive step originally ran positional `nixos-rebuild
  rollback`, which nixos-rebuild-ng rejects — fixed 2026-10-18 to
  `--rollback switch` (see the CONTRADICTION block in
  `concepts/nixos-generations-activation.md` for the forensic trail). The
  guard-first ordering (degrade to notify-only on failed rollback) is
  deliberate.

## Distributed building (opportunistic per ADR-0000)

Enrollment is split dial-side/accept-side:

- **Dial side** `modules/common/distributed-builds.nix`: `nix.distributedBuilds =
  true`, `nix.settings.builders-use-substitutes = true`, `nix.buildMachines` from
  `constants.buildHosts` (every name in `constants.nix builders` list minus
  self): primary entry per peer over the mesh with `protocol = "ssh-ng"`,
  `speedFactor = 10`, `maxJobs = 4`, `systems = [ "x86_64-linux" ]`, plus a
  `speedFactor = 1` Yggdrasil `-ygg` backup alias when harvested. SSH config
  aliases (`programs.ssh.extraConfig`) dial `HostName` = mesh IP
  (`constants.host.<h>.ip`, 10.0.0.0/24), `Port 42069` (`constants.sshPort`),
  `User remotebuild`, `IdentityFile /root/.ssh/remotebuild` (sops-encrypted
  `remotebuild/key`), `ConnectTimeout 3`.
- **Accept side** `modules/remote-builder.nix`, imported by `modules/nebula.nix`
  for every mesh member: user `remotebuild` (isSystemUser, real login shell —
  ssh-ng runs `nix-daemon --stdio` through it), `openssh.authorizedKeys.keys`
  for each peer's root key, `nix.settings.trusted-users = [ "remotebuild" ]`
  (required for unsigned closure copy; without it, "lacks a signature by a trusted
  key" errors — see `sources/nix-manual-distributed-builds.md`),
  `nix.nrBuildUsers = 64`, `max-jobs = 6`, and
  `boot.binfmt.emulatedSystems = [ "aarch64-linux" ]` on x86_64 hosts.

The dynamic emulator has a sharp edge: when a registration is not
`fixBinary`, nixpkgs puts `/run/binfmt` in `nix.settings.extra-sandbox-paths`,
and nix stats every entry while setting up a sandbox. If tmpfiles did not
create the directory (`d /run/binfmt 0755 -`), **every** build on the host
fails, including x86_64 ones: `error: getting attributes of path
"/run/binfmt": No such file or directory` — observed on woody 2026-12-03.
Woody now sets `boot.binfmt.preferStaticEmulators = true`: the static qemu is
preloaded by the kernel's `F` flag at registration, so `extra-sandbox-paths`
drops `/run/binfmt` entirely and a missing directory cannot break the
publisher. It is host-local because the static qemu closure is ~264M versus
~126M for the dynamic one; the 1-2G VPS builders keep the dynamic emulator.
A host stuck on the old configuration can be unblocked once with
`systemd-tmpfiles --create --prefix /run/binfmt` before the next build.

Builders are accelerators only: absent or unreachable ⇒ fallback to local
builds (ADR-0000 update independence). No host may require another to update.

## Traps

### 1. A rebuild that restarts services can break mesh peers — observed pattern
Switch activates by diffing unit files; any changed unit restarts/stops+starts that
service (`sources/nixpkgs-system-switch.md`). Nebula is no exception
(`services.nebula.networks.mesh`): a deployment that changes a nebula option,
package, or firewall rule restarts `nebula@mesh`. **Observed 2026-10-17: a fleet
deployment restarted `nebula@mesh` at 19:33 and a VPS then appeared "dead" to its
peers.** Why upgradeHealth would (not) catch this:

- Catches: `nebula@mesh` re-entering `systemctl --failed` after
  `settleDelay` (default `5m`) → rollback + reboot (`modules/common/upgradeHealth.nix:41-63`).
- Does **not** catch: the common case where the restart *succeeds* (unit active) but
  mesh connectivity is still broken (handshake/config quirk, firewall mismatch, peer
  not reconnecting). `systemctl --failed` is the *entire* health signal by design
  (ADR-0007, "Health signal is exactly the set of failed systemd units"); ADR-0007
  Risks already note "Fails that don't produce failed units (HTTP 500s) are not
  detected — probes are a parked follow-up." Mesh-flap detection is exactly this
  blind spot: it would need peer probes over the mesh, not unit state.
- Same family: a unit that *was failing before* the upgrade triggers one
  unnecessary rollback+reboot, then the guard stops the loop (ADR-0007 Negative).

### 2. Distributed builds riding the same mesh
Remote builds SSH to 10.0.0.x:42069 over nebula; a `nebula@mesh` restart mid-build
kills in-flight SSH jobs (ConnectTimeout 3 marks the builder down) and the build
falls back locally — acceptable under ADR-0000, but expect stray "build failed on
<host>" during mesh restarts. `knownHosts` for builder hosts come from
`secrets/common/ssh/` (`global/constants.nix:69-83`).

### 3. autoUpgrade skip semantics
With `allowReboot` and a kernel-producing generation arriving 22:00–08:00, the
change is *not applied at all* — the host stays on the old generation until a
window run (upstream prints "Outside of configured reboot window, skipping.",
`sources/nixpkgs-autoupgrade-module.md`). Working as designed, easy to misread as
"upgrade broken".

### 4. Interactive rebuild blocked by the health scheduler's predecessor
The current scheduler unit returns immediately (transient timer); its commented
history is instructive: the settle delay once sat in a blocking preStart of a
`multi-user.target` oneshot, stalling every interactive rebuild by `settleDelay`
(`upgradeHealth.nix:30-37`). Anything else hung off `multi-user.target` with a slow
preStart re-imports that bug (switch-to-configuration waits for its target).

> Cross-reference: the positional `nixos-rebuild rollback` contradiction lives in
> `concepts/nixos-generations-activation.md` (verified against
> `nixos-rebuild-ng-26.11` installed on fleet machines).
