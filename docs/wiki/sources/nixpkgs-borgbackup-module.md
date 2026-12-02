# Source: services.borgbackup module (nixpkgs master)

`status: current (researched 2026-10-17)`

- Module: `nixos/modules/services/backup/borgbackup.nix` — https://raw.githubusercontent.com/NixOS/nixpkgs/master/nixos/modules/services/backup/borgbackup.nix
- Consumer: `concepts/backup-stack.md`

## Server side: `services.borgbackup.repos.<name>`

- Options: `path` (`/var/lib/borgbackup` default → repo sets explicit per-repo paths), `user`/`group` (default `borg`), `authorizedKeys` / `authorizedKeysAppendOnly` (listOf str), `allowSubRepos`, `quota` (`"100G"` style str, `--storage-quota`).
- Authorized-key entries get a **forced command**: `command="cd <path> && borg serve --restrict-to-repository . [--append-only] [quota]",restrict <key>` — clients connect `borg@host:.` (colon-dot) and never need the absolute path.
- `authorizedKeysAppendOnly` = client can only append archives; **append-only is not tamper-proof**: a client may still mark archives deleted (pruning with full write access removes them from disk).
- Repo dir is created/maintained by oneshot `borgbackup-repo-<name>.service`; key requirement assertion: at least one key or appendOnly key.
- NixOS system user `borg` created declaratively with `useDefaultShell`.

## Client side: `services.borgbackup.jobs.<name>`

- Key options: `paths` XOR `dumpCommand` (assertion: exactly one), `createCommand` (`create`|`import-tar`), `repo` (remote `user@host:.` or local path — local ⇒ `RequiresMountsFor`), `encryption.mode` (enum repokey/keyfile/repokey-blake2/.../authenticated/`none`; non-none ⇒ passphrase/passCommand assertion), `compression` (`lz4` default; repo uses `auto,lzma`), `startAt` (systemd.time; empty list disables timer; timer `Persistent=persistentTimer`, waits `network-online.target` when remote), `preHook`/`postHook`/`postCreate`/`postPrune`, `extraArgs`/`extraInitArgs`/`extraCreateArgs`/`extraPruneArgs` (bash-array expansion style), `environment` (e.g. `BORG_RSH = "ssh -i <key>"`), `user`/`group` (root default), `doInit` (auto `borg init`), `appendFailedSuffix` (`.failed` until create succeeds, then renamed), `prune.keep` (+ `prune.prefix` glob), `failOnWarnings` (warning rc 1 tolerated by default), `inhibitsSleep`, `readWritePaths`, `persistentTimer`, `wrapper` (`borg-job-<name>` in PATH).
- Service unit `borgbackup-job-<name>` runs with idle CPU/IO scheduling, `ProtectSystem=strict`, R/W only into `~/.config/borg`/`~/.cache/borg` + `readWritePaths`; timer `borgbackup-job-<name>.timer`.
- `borgmatic` exists as a separate option family (`services.borgmatic.*`) — alternative, not used in this repo.
