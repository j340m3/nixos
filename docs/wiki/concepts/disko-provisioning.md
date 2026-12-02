---
status: current (researched 2026-10-17)
sources: sources/disko.md, sources/disko-image-compat.md; repo: hosts/headless/bootstrap/default.nix, hosts/headless/bootstrap-impermanent/default.nix, hosts/headless/mrpotatohead/disk-config.nix, flake.nix:168-198, docs/adr/0009
topic: disko layouts + image outputs in this repo, the compat overlay, and the actual provisioning path
---

# Disko provisioning (this repo)

## Layouts

**bootstrap** (`hosts/headless/bootstrap/default.nix`, inline `disko.devices` :157-232) — GPT on `/dev/vda`, `imageSize = "2G"`:
- `boot` 1M `EF02` (BIOS/GPT for GRUB MB R, `priority = 0`), `ESP` 512M `EF00` vfat `/boot` (`priority = 1`), `root` `100%` btrfs `/` (`compress=lzo nosuid nodev`).
- `disko.enableConfig = false` + hand-rolled `fileSystems."/"`/`"/boot"` (/dev/vda3, vda2). Rationale (in-file comment): disko-generated fileSystems mount **by GPT partition name**, which `fdisk` happily overwrites — then a failed redeploy leaves the old image config unbootable. Hand-rolled paths avoid that coupling.
- Recovery-host ergonomics: systemd-networkd DHCP on `eth0` (`net.ifnames=0`), root authorized keys declared, sshd on the repo sshPort, volatile journald + `R /var/log/journal` tmpfiles rule (ships no logs), btrfs autoScrub + beesd, 1G swapfile.

**bootstrap-impermanent** (`hosts/headless/bootstrap-impermanent/default.nix`) — same GPT trio, but partition 3 is btrfs mounted **`/nix`** (`compress-force=zstd`), and disk root is `nodev."/" = { fsType = "tmpfs"; … mode=755 }` — the tmpfs root must be declared *inside* `disko.devices` so disko can mount it during image generation (in-file comment :238-239). Imports `impermanence.nixosModules.impermanence`; users are fully declarative (`mutableUsers = false`).

**mrpotatohead** (`hosts/headless/mrpotatohead/disk-config.nix`, disko as module in host config, not an image) — GPT `/dev/vda`: 1M EF02 + 500M ESP (/boot) + `root` `100%` → `type = "lvm_pv"` in vg `pool` → lv `root` `100%FREE` btrfs `/` (`compress-force=zstd nosuid nodev`). i.e. disko BIOS+LVM example shape.

## Image outputs & the compat overlay (flake.nix)

```nix
mkImage = host: (self.nixosConfigurations.${host}.extendModules { modules = [ diskoImageCompat ]; })
                 .config.system.build.diskoImages;
packages.image = mkImage "bootstrap";
packages.image-impermanent = mkImage "bootstrap-impermanent";
```

- `config.system.build.diskoImages` = the **sandbox** image path of disko's two-build options (sources/disko.md §3 slower + no secret embedding — fine, no LUKS here). `diskoImagesScript` is the alternative that boots the QEMU VM out-of-sandbox with `--build-memory`.
- The build runs the host config in **QEMU** and images `/dev/vda` — device letters are disko-internal ("whether your VPS calls it sda or vda doesn't matter", bootstrap comment :170-173); only the hand-rolled `fileSystems` must match the *target machine's* naming (vda everywhere here; `mkDefault` so a host can override).
- `diskoImageCompat` overlay (flake.nix:176-188) tags `pkgs.aggregateModules` output with `passthru.target = "bzImage"` because the pinned nixpkgs' vmTools rejects a kernel without `target` and disko doesn't set `kernelModules` — see sources/disko-image-compat.md for the upstream state (module-closure half of the fix landed: disko PR #1116, 2025-09; the `target` tag is still on the repo at this flake.lock; `kernelModules` not used by disko master either).

## Provisioning flow (ADR-0009)

1. `nix build .#packages.x86_64-linux.image` (or `image-impermanent`) → `result/*.raw` (~2G, named after the disk attr).
2. `dd` the raw image over SSH directly onto the target disk (=`cat/xz | ssh host 'dd of=/dev/…'`); chosen over nixos-anywhere because several VPSes have **<1 GB RAM** — installer-based flows don't fit (ADR-0009 rejected alternative).
3. Reboot → the bootstrap host comes up (ssh on 2222/default port, DHCP) → set the real hostname/host config in the flake and `nixos-rebuild switch` into it (network params: `net.ifnames=0`, systemd-networkd, stateVersion 25.05).
4. Re-provisioning = same three verbs. Provider-panel partitioning consciously avoided.

## Pitfalls

- **enableConfig=false** means the *image's* bootability and the *running* config's mount list are separate truths — keep `fileSystems` in sync with the layout by hand.
- **imageSize** must exceed the toplevel closure inside the image build (bootstrap keeps a minimal profile so 2G fits; disko docs default 10G).
- `boot`/`ESP` `priority` ordering is what puts the MBR region at LBA 0 and the ESP second — don't reshuffle.
- On the impermanent variant, forgetting `nodev."/"` inside `disko.devices` breaks image *generation* (nothing to mount as root in the QEMU VM).
- The image build carries an **x86_64 assumption** ("bzImage") — deliberately scoped to the `mkImage` calls only.
