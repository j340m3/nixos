# Concept: Game servers stack — Minecraft (Java+Bedrock) & Minetest/Luanti on NixOS

**Status:** current (researched 2026-10-17) · Sources: repo paths inline +
`sources/nix-minecraft-readme.md`, `sources/nix-minecraft-module-source.md`,
`sources/nixpkgs-luanti-module.md`, `sources/systemd-resource-control-man.md`,
`sources/aikar-flags-papermc.md`, `concepts/ram-footprint.md`.

## Three servers, three deployment styles

| Server | Host | Style | Module |
|---|---|---|---|
| Minecraft Java (Paper) | jessie | nix-minecraft flake, native systemd unit | `modules/minecraft-java.nix` (see dev state) |
| Minecraft Bedrock ("Klassenserver") | jessie | podman container `itzg/minecraft-bedrock-server` | `modules/minecraft-bedrock.nix` |
| Minetest/Luanti ("Bergmänners", voxelibre) | pricklepants | nixpkgs native module | `modules/minetest.nix` |

No nixpkgs module exists for Bedrock (the proprietary `bedrock_server` zip was
never packaged upstream — gists only), hence the container; documented
community pattern: adyxax 2024-04 blog (`sources/nixpkgs-luanti-module.md`).

## Java/Paper wiring (jessie)

- `modules/minecraft-java.nix` imports `inputs.nix-minecraft.nixosModules.minecraft-servers`
  + overlay (`flake.nix:37-40`, input pinned rev `ef9ae921161498a28b08fd4656ed44aff87cda67`,
  `nixpkgs.follows` → shared nixpkgs). Options actually used:
  `services.minecraft-servers.{enable, eula, openFirewall, dataDir}`,
  `servers.java.{enable, package = pkgs.paperServers.paper, jvmOpts, serverProperties}`.
  README-imagined `jvmInitialMemory`/`jvmMaxHeap`/`restartIfChanged` do not
  exist — heap is set via `jvmOpts`, restart via `servers.<name>.restart`
  (default `"always"`).
- Unit name: **`minecraft-server-java`** (`minecraft-server-<name>`); the module
  overrides `serviceConfig = { MemoryHigh = "1500M"; OOMScoreAdjust = 500; }`
  → java is throttled first and dies first on OOM, before bedrock/OS
  (`minecraft-java.nix:42-45`; semantics per systemd man digest: MemoryHigh =
  soft throttle, positive OOMScoreAdjust = killed first).
- JVM: fixed `-Xms1024M -Xmx1024M` + full Aikar G1 set +
  `--add-modules=jdk.incubator.vector`. **Cargo-culting caveat**: PaperMC says
  ≥6GB is where these flags pay off; at 1G the community guidance is plain
  fixed heap. Kept "tuned for a small heap" — fallback documented in
  `sources/aikar-flags-papermc.md`.
- serverProperties: `white-list = true` (declarative whitelist file not
  populated — commands manage it, per README semantics), `max-players = 5`,
  `view-distance = 6`, `simulation-distance = 4` (1-core compensation),
  difficulty 3, gamemode 1.
- **jvmOpts trap** (module source): interpolated **unquoted** into the tmux
  start line — one space-separated string, never embedded newlines
  (`minecraft-java.nix:24-25`).
- Paper needs network at first start (paperclip downloads unless the vanilla
  jar is linked to `cache/mojang_{version}.jar` — README offline note).

## Bedrock wiring (jessie, container)

- Podman backend, container `klassenserver` = `docker.io/itzg/minecraft-bedrock-server`,
  env-var config (EULA/DIFFICULTY/ALLOW_CHEATS/VERSION=LATEST, TZ Europe/Berlin),
  ports `19132:19132/udp` (v4+v6), volume `/nix/persist/minecraft/klassenserver:/data`.
- Second instance (`emeliebjorn`, port 19133) commented out; firewall still opens
  19133 (harmless residue).
- `update-containers` timer 02:00 daily pulls images but **never fails the
  unit** on a bad pull (a failed unit would trigger `upgradeHealth` OS rollback
  — `minecraft-bedrock.nix:84-89`).

## Minetest/Luanti wiring (pricklepants)

- nixpkgs `services.minetest-server`: port 30000, `gameId = "voxelibre"`,
  inline `config` attrset → generated minetest.conf; IPv6 on; `server_announce =
  false` (not listed publicly). Package is `luanti` post-rename (25.05);
  option name rename is still an open nixpkgs issue (#400136).
- State: `/var/lib/minetest` (`StateDirectory`); borg job backs
  `/var/lib/minetest/.minetest` with stop/start around the backup (pricklepants
  root is persistent — no impermanence module imported).

## Ports / firewall matrix

| Service | Port | Opened by |
|---|---|---|
| Paper (java) | **25565/tcp** | nix-minecraft `openFirewall` (UDP only with `enable-query`; RCON 25575 only with `enable-rcon` — neither on) |
| Bedrock | **19132/udp** (+19133 residue) | `networking.firewall.allowedUDPPorts` (`minecraft-bedrock.nix:62-66`) |
| Luanti | **30000/udp** (+30000/tcp opened too) | `modules/minetest.nix:35-36` |

## Resource profile — jessie (1 core / 1.8GB) vs pricklepants

jessie (game co-location, guards wired by hand):
- `zramSwap.enable = false` — uses a real **4G swapfile** `/nix/persist/swapfile`
  (`hardware-configuration.nix:116-121`); jessie's tmpfs-root incident is why
  root is now btrfs subvolume (comment at `hardware-configuration.nix:62`).
- **`commonMem` NOT enabled** on jessie → no earlyoom, no blanket MemoryMax
  ceilings (`modules/common/mem.nix` defaults off; only pricklepants sets
  `commonMem.enable = true`). Memory pressure there is handled by: java unit
  MemoryHigh/OOMScoreAdjust (above), 4G disk swap, kernel OOM killer.
- Competing load: `nix.settings.{nice = 15; max-jobs = lib.mkForce 1}` — remote
  builds arrive niced, one at a time; **no CPUQuota** ("would idle the core
  whenever the game is quiet", `jessie/default.nix:53-60`). beesd
  `--loadavg-target 1.0` keeps dedup CPU bounded.
- earlyoom on pricklepants *prefers* to kill `minetest`/`java`/`vaultwarden`
  and never `sshd`/`nix-daemon` etc. (`mem.nix:23-53`); luanti is capped
  MemoryHigh 400M / MemoryMax 512M there (`mem.nix:115-118`).

## Persistence + backups

- Java data: `dataDir = "/nix/persist/minecraft"` → world at
  `/nix/persist/minecraft/java` (survives impermanence; the module may want a
  snapshot dir later — noted in dev state).
- **Uncommitted cross-module coupling**: `minecraft-java.nix` extends the
  *existing* `services.borgbackup.jobs.minecraft-bedrock` (defined in
  `minecraft-bedrock.nix`, 02:30 daily, `preHook = podman stop --all`) with
  `paths += /nix/persist/minecraft/java` and `mkBefore`/`mkAfter` hooks so java
  stops *before* all containers and starts *after* them
  (`minecraft-java.nix:47-53`). Minetest has its own daily borg job with the
  same stop/start pattern (`modules/minetest.nix:42-51`).
- nix-minecraft `restart = "always"` default means a systemd stop (as during
  backup) cleanly sends `stop` via tmux, but an in-game `/stop` auto-restarts.

## Development state (uncommitted, 2026-10-17)

`modules/minecraft-java.nix` is a brand-new file: `AM` in git status, this
week's work, plus edits to `hosts/headless/jessie/default.nix` (import +
nix nice/max-jobs) and `HOSTS.md`/`global/constants.nix`. Already wired with
the systemd caps and borg ride-along; possible next steps mentioned in-code:
none — treat current shape as near-final until committed.
