---
status: current (researched 2026-10-17)
sources: sources/impermanence.md, sources/sops-nix.md; repo: modules/persistence.nix, hosts/headless/jessie/{default,hardware-configuration}.nix, hosts/headless/bootstrap-impermanent/default.nix, hosts/headless/pricklepants/default.nix
topic: impermanence as used here — what persists where, ephemeral-root variant, sops/ssh/nebula state
---

# Impermanence & persistence (this repo)

## The module (modules/persistence.nix)

Imports `inputs.impermanence.nixosModules.impermanence` (:10) and mounts the persistent root at **`/nix/persist`** (`hideMounts = true`). Bind-mount pattern exactly per sources/impermanence.md (`directories` = bind mounts, `files` = bind-or-symlink).

- `directories`: `/var/lib/bluetooth`, `/var/lib/nixos` (uid/gid maps — mandatory to persist user IDs), `/var/lib/systemd/coredump`, `/etc/NetworkManager/system-connections`.
- `files`: `/etc/machine-id`.
- `users.jeromeb`: desktop dirs + Steam + keyrings + `.config`, **conditionally** (`users.users ? "jeromeb"`) so the same module stays inert on headless hosts ({}).
- ssh host keys survive via `environment.etc."ssh/ssh_host_*".source = "/nix/persist/etc/ssh/…" (rsa + ed25519)` (:49-53) — symlink-into-persistent rather than `files` bind. Same mechanism for `machine-id` (:54).
- sops: `sops.age.sshKeyPaths = [ "/nix/persist/etc/ssh/ssh_host_ed25519_key" ]` (:55-57) — decryption uses the **persisted** host key.
- Tripwire (in-file): `#fileSystems."/etc/ssh".neededForBoot = true;` is **commented out** (:58) — sops-nix's documented failure mode (`Cannot read ssh key: no such file`, sources/sops-nix.md) is only avoided because `/nix/persist`-based etc.-bindings are ordered early enough today.

## jessie — the persistence host (not wiped)

`hosts/headless/jessie` imports persistence.nix. Its hardware-configuration tells the history (:60-67): root **used to be a 4G tmpfs** which filled when `/var/log/journal` + rsyslog landed in RAM ("tmpfs pages: unswappable ram"); root is now a **btrfs subvol `@root` on `/dev/vda3`** (the same device as the top-level `/nix` mount; systemd orders `RequiresMountsFor` — the subvolume had to be created once by hand). So jessie is *partial purity*: declared state survives via bind mounts, and root itself now persists `@root` too — rebuild-vs-reboot is safe. Swap deliberately lives in persistent space: `/nix/persist/swapfile` (4G).

## bootstrap-impermanent — the true ephemeral variant

tmpfs root (mode 755) + btrfs `/nix` partition; no `environment.persistence` entries (only `donquezz` user + keys are declarative; stateVersion 25.05). Consequences per sources/impermanence.md tmpfs caveats: any state written outside `/nix` vanishes on reboot — journald is already configured volatile by design (in-file comment "recovery host, ships no logs"); ssh host keys are **regenerated every boot** (no persistence of `/etc/ssh`), which is acceptable for a scratch/image-host but means known-host entries will churn.

## Files that MUST persist (checklist for any ephemeral host)

- `/var/lib/nixos` — without it, UID/GID assignments jump after reboot (impermanence README lists it in every example; persistence.nix carries it).
- `/etc/machine-id` — journald naming, machine-id-stable things.
- **ssh host keys** (or you break known_hosts + can't decrypt sops) — this repo binds the ed25519 key into `sops.age.sshKeyPaths`.
- **sops age key** when `sops.age.keyFile` is used — pricklepants uses `/var/lib/sops-nix/key.txt` (pricklepants/default.nix:102). pricklepants itself is **not** impermanent (persistent disk) so it survives; but the paper rule (sources/sops-nix.md "Impermanence: the decryption key must be persisted and mounted early", e.g. `sops.age.keyFile = "/nix/persist/var/lib/sops-nix/key.txt"`) applies to any future ephemeral host that uses `keyFile` instead of ssh-derived keys.
- **nebula/WG-adjacent state**: nebula secrets here are already persistent-pathed (`/nix/persist/etc/nebula/{ca,self}.{crt,key}` — pricklepants sops secrets override `path` to the persistent tree :215-229); no nebula state lives under `/var/lib` in these configs, so the generic "/var/lib/*vpn* state gets wiped" pitfall from upstream discussions doesn't bite this repo's layout.
- WireGuard: wg0 has no on-disk state (keys come from sops at activation each boot) — nothing to persist on ephemeral hosts *if* sops access is sane.

## Rebuild-vs-wipe semantics

- A rebuild (`nixos-rebuild switch`) re-asserts configuration; ephemeral state under tmpfs roots gets re-created declaratively (impermanence creates missing dirs with the configured user/group/mode).
- A **wipe** (reboot on ephemeral, or re-dd of a bootstrap image) discards *state* but not *config* — generations live in `/nix` (persistent on the impermanent variant). Rollback granularity differs: generations roll back packages/config, wipes roll back everything outside `/nix` and the declared persistence list.
- ADR-0009 negative consequence to remember: tooling that assumes real state (`upgradeHealth`'s `/var/lib` guard, ADR-0007) is excluded on ephemeral hosts by design.
