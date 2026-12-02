---
status: current (researched 2026-10-17)
source: https://github.com/nix-community/impermanence — README.org (master, checked 2026-10-17); further reading: etu tmpfs-as-root blog, grahamc "erase your darlings", willbush impermanent-nixos
topic: impermanence module options, ephemeral-root patterns, pitfalls
---

# Source: nix-community/impermanence

## Concept

You pick which files/directories survive reboots; the rest is thrown away. Requires: a root filesystem that gets wiped (tmpfs or rotated subvolume), one persistent storage mount, and the module that **bind mounts** (directories) or **symlinks** (files) between the persistent root and `/`.

## System setup patterns (README)

- **tmpfs root** — easiest, no repartition (`fileSystems."/" = { device = "none"; fsType = "tmpfs"; options = ["defaults" "size=25%" "mode=755"]; }`). Drawbacks: big files → OOM/disk-full (RAM is the disk); crash/power-loss before moving state = gone.
- **BTRFS subvolume rotation** — real FS as root, cleaned between boots: `boot.initrd.postResumeCommands` moves the old `root` subvol into `old_roots/<timestamp>`, recursively deletes old roots > 30 days, creates fresh `root`. Keeps recent roots for crash recovery; no RAM ceiling.
- Persistent + ephemeral volumes both must be `neededForBoot = true` or boot breaks ("Make sure all your persistent and ephemeral storage volumes are marked with neededForBoot").

## NixOS module

`inputs.impermanence` flake output `nixosModules.impermanence` adds `environment.persistence.<path>` — an attrset of submodules keyed by persistent-storage path (multiple roots allowed, e.g. backed-up vs not):

- `enable` (default true), `hideMounts` (adds `x-gvfs-hide`), `allowTrash`.
- `directories`: string list or `{ directory; persistentStoragePath; user; group; mode; }` — bind-mounted; user/group/mode only used when creating fresh dirs in persistent storage (changing later has no effect).
- `files`: string list or `{ file; parentDirectory { user; group; mode; }; method; }` — method `"auto"` (default) = **bind mount if the file exists in persistent storage, symlink otherwise**; `"symlink"` forces symlinks ("only change if 'auto' gives you issues").
- `users.<name>.{directories,files}` — paths prefixed by the user's home.
- Home-Manager twin `home.persistence.<path>` requires the HM NixOS module + the impermanence NixOS module.
- Lock-file hygiene: `impermanence.inputs.nixpkgs.follows = ""; home-manager.follows = "";` drops the dev-only deps from your lock.
