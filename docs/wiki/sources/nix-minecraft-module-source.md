---
title: nix-minecraft module source (modules/minecraft-servers.nix, master)
url: https://raw.githubusercontent.com/Infinidoge/nix-minecraft/master/modules/minecraft-servers.nix
kind: primary
accessed: 2026-10-17
---

# nix-minecraft module source digest

Read from `master` (rev `ef9ae921161498a28b08fd4656ed44aff87cda67` is the pinned
lock). README lags the module; this is the ground truth.

## Unit shape

- One systemd service per enabled server, named **`minecraft-server-<name>`**
  (visible in the sockets mapping `name = "minecraft-server-${name}"`). This is
  what host overrides target — the repo does
  `systemd.services."minecraft-server-java".serviceConfig` in
  `modules/minecraft-java.nix:42`.
- Management system default = **tmux** (`Type = "forking"`):
  `ExecStart`-equivalent preStart-ish start runs
  `tmux -S <sock> new -d <server package exe> ${server.jvmOpts}` — **jvmOpts is
  interpolated unquoted**, so a single space-separated string is correct and
  embedded newlines would execute as separate shell commands (repo comment,
  `modules/minecraft-java.nix:24-25`). An alternative `systemd-socket`
  management system exists (`Type = "simple"`, stdin via FIFO socket).
- `restart` default = **`"always"`**; start-limit 5 times / 2 minutes guards
  crash loops (README); with tmux, `no`/`always` are the safe values.

## Firewall wiring (`networking.firewall` in config)

- Per openFirewall server: TCP = `server-port` (default **25565**) + RCON 25575
  only if `enable-rcon`; **UDP = only the query port if `enable-query`**.
  i.e. plain java servers need **25565/tcp** only.
- Assertion: two openFirewall servers must not share `server-port` (25565 default).

## Other wiring

- EULA assertion (`services.minecraft-servers.eula = true` required).
- User `minecraft` (`isSystemUser`, group `minecraft`, home = dataDir, mode 770);
  tmux HACK: `PrivateUsers` maps everyone but root/minecraft to `nobody`, so the
  service runs `tmux server-access -aw nobody`.
- `whitelist.json`/`ops.json`/`banned-players.json` and `eula.txt` are generated
  as normalized `symlinks`/`files` entries.
- `serverProperties` supports nested `configType` submodules (e.g.
  `servers.<name>.serverProperties.<key>.value`), not just raw attrset values.
- tmpfiles rule creates `d '<dataDir>/<name>' 0770 minecraft minecraft`.
- `servers.<name>.jvmOpts` type:
  `coercedTo (listOf str) (concatStringsSep " ") (separatedString " ")` —
  accepts a list or one string; **default `-Xmx2G -Xms1G`**.
- Conflict assertion with the nixpkgs `services.minecraft-server` module if the
  same `dataDir` is used.
