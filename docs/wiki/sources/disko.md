---
status: current (researched 2026-10-17)
source: https://github.com/nix-community/disko — README.md, docs/reference.md, docs/disko-images.md, docs/disko-install.md (master, checked 2026-10-17)
topic: disko declarative disk layouts, CLI modes, image generation paths
---

# Source: nix-community/disko

## What it does (README)

Declarative disk partitioning for NixOS — the one install step that was manual. For unattended installs, crash re-installs, or N identical servers. Supports GPT/MBR/mixed tables; LVM, mdadm, LUKS; ext4/btrfs/ZFS/bcachefs/tmpfs; recursive layouts. Can be used from an installer NixOS, with nixos-anywhere (remote installs), or as `disko.nixosModules.disko` inside an existing NixOS config.

## Canonical config shape (README)

```nix
disko.devices.disk."my-disk" = {
  device = "/dev/sda";
  type = "disk";
  content = {
    type = "gpt";
    partitions."ESP" = { type = "EF00"; size = "500M"; content = { type = "filesystem"; format = "vfat"; mountpoint = "/boot"; }; };
    partitions."root" = { size = "100%"; content = { type = "filesystem"; format = "ext4"; mountpoint = "/"; }; };
  };
};
```

Module-option reference for the recursive types lives in `lib/types/` + `example/` (docs can't yet be auto-generated); top-level device types: `disk`, `lvm_vg`, `zpool`, `nodev`, `mdadm`, `bcache`, `file`. Key leaf options: `device`, `imageSize`, `imageName`, `content.type/content.*`, `mountpoint`, `mountOptions`, `priority` (GPT ordering).

## CLI modes (docs/reference.md)

`disko [ -m|--modeMODE ] disk-config.nix | --flake uri#name` — flake configs are discovered under `.diskoConfigurations` or from the disko module of that `nixosConfigurations` entry. Modes:

- `destroy` — unmount + wipe partition tables
- `format` — create partitions/zpools/lvms/filesystems that don't exist yet
- `mount` — mount at `--root-mountpoint` (default `/mnt`)
- `format,mount`, `destroy,format,mount` (formerly `--mode disko`)
- `--dry-run`, `--yes-wipe-all-disks`, `--no-deps`, `--debug`

(There is no separate `boot` mode in current reference.md; bootloader install happens via the NixOS install inside `disko-install`/image builds.)

## Image generation (docs/disko-images.md)

1. Config needs `disko.nixosModules.disko` + the disk config + `disko.devices.disk.<d>.imageSize` (e.g. "10G" — too small ⇒ build fails to fit the closure).
2. Script path (default): `nix build .#nixosConfigurations.<h>.config.system.build.diskoImagesScript` then `sudo ./result` — **boots the config in a QEMU VM**, runs disko + nixos-install inside, drops `<disk-name>.raw` in CWD. Flags: `--pre-format-files`/`--post-format-files` (LUKS keys etc.), `--build-memory` (default 1024 MiB).
3. Sandbox path: `nix build .#nixosConfigurations.<h>.config.system.build.diskoImages` — result in the store (`./result/<disk>.raw`); slower (copy out after build) and no secure secret embedding (fine for LUKS-less configs like this repo's).
4. Custom name via `disko.devices.disk.<drive>.imageName`; cross-arch via `disko.imageBuilder.enableBinfmt = true`. VM tests: qemu with virtio + OVMF example in the doc.

## disko-install (docs/disko-install.md)

`disko-install --flake <uri>#<host> --disk <name> <device>` — one-step "partition + install" replacement for `disko` + `nixos-install` (needs a booted Nix media; does not fit sub-1 GB VPSes — see ADR-0009 for why this repo uses raw `dd` instead).
