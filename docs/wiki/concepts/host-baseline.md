# Concept: host baseline (OS plumbing below services)

Status: current (researched 2026-10-17)

Grounds: `modules/common/default.nix` + every file it imports, `hosts/headless/bootstrap/default.nix`,
`global/constants.nix`. Layer note — this page sits **between** existing
concepts: autoUpgrade/upgradeHealth/distributed-builds story lives in
`concepts/nixos-rollout-automation.md`, nix.gc/journald bounds in
`concepts/nix-store-disk-control.md`, zram/oomd math in
`concepts/ram-footprint.md`, sops key provisioning in `concepts/sops-nix.md`,
memory-cap details on `sources/systemd-resource-control-man.md`. Here: which
ports, users, secrets, locale, swap, limits and tokens **every fleet host gets
as OS plumbing**.

## What `import modules/common` gives a host (`modules/common/default.nix`)

`update.nix`, `upgradeHealth.nix`, `ssh.nix`, `ssh-identities.nix`,
`locale.nix`, `sops.nix`, `rate_limiting_avoidance.nix`, `zram.nix`,
`domain.nix`, `distributed-builds.nix`, `mem.nix` (exported option, off unless
host opts in), `ulimit.nix`, `agent-md.nix` (/etc/nixos/AGENT.md pointer, see
below), and `users/donquezz.nix` (path
`../../users/donquezz.nix` — repo-root `users/`, there is no
`modules/common/users/` dir). Guests (commented out): `lockup.nix`, `ntp.nix`.
Also: `postgresBackup.nix` lives in modules/common but is
opt-in (only hosts importing it get dumps; story in `concepts/backup-stack.md`),
and `distributed-builds.nix` is the dial side of the remote-build story — told
fully in `concepts/nixos-rollout-automation.md`. Also sets
`nixpkgs.config.permittedInsecurePackages = [ "radicle-node-1.10.3" ]`
(radicle marked insecure: unencrypted node traffic).

Imported by hosts: buzz, jessie, mrpotatohead, pricklepants (+ woody, slinky,
lenny, rex). **Not** by bootstrap, the pure-baseline image host (see below).

## Fleet SSH baseline (`modules/common/ssh.nix` + `constants.nix`)

- Settings (`services.openssh`): port list `[ constants.sshPort ]` (42069,
  `global/constants.nix:60`), PasswordAuthentication false,
  KbdInteractiveAuthentication false, PermitRootLogin "no", AllowGroups
  wheel/remotebuild/borg (remotebuild = the distributed-builds login user;
  borg = backup forced-command logins, cf. `concepts/backup-stack.md`),
  AllowTcpForwarding no, AllowAgentForwarding no, TCPKeepAlive no,
  ClientAliveCountMax 2, MaxAuthTries 3, MaxSessions 2, and
  `AuthenticationMethods = "publickey"` (exact-method pinning; a commented
  `publickey,keyboard-interactive:pam` variant awaits a future TOTP-PAM
  experiment — the commented google-authenticator PAM block right above it,
  ssh.nix:25-41, is that experiment's skeleton).
- Firewall: explicit hole `allowedTCPPorts = [ 42069 ]` (redundant with
  openssh's own `openFirewall = true` default — belt-and-braces against a
  host turning the default off), plus three more layers:
  `services.fail2ban` (`ignoreIP = [ "10.0.0.0/8" ]` — nebula mesh logins
  can never be banned), `services.endlessh` tarpit on **port 22**
  (`openFirewall = true`; upstream warns port 22 "may conflict with
  services.openssh" — fine here precisely because openssh moved to 42069),
  and a nebula inbound rule admitting SSH over the mesh on 42069
  (ssh.nix:70-77).

Upstream mapping (`sources/nixpkgs-ssh-module.md`): what the module does above
is pure `settings.*` freeform + module-managed `Port` lines — no extraConfig,
no listenAddresses, startWhenNeeded left false (daemon mode), so
`AuthenticationMethods` and co. are validated by the build-time
`sshd -G -T` check. Unusual-on-purpose bits: endlessh-doctoring-port-22, and
`denyusers`/`banner` not used.

Common defaults NOT set: no `AuthorizedKeysFile` narrowing (both
`%h/.ssh/authorized_keys` + `/etc/ssh/authorized_keys.d/%u` stay in play),
no `startWhenNeeded` flip; finer kernel/service hardening is the separate,
jessie/mrpotatohead-only `modules/hardening.nix`
(see `syntheses/hardness-and-resilience.md`).

## Fleet identities: committed pubs, sops privs (`modules/common/ssh-identities.nix`)

Lawful split of private facts vs public facts:

- For every `constants.buildHosts` name (= the 5 mesh builders: pricklepants,
  buzz, mrpotatohead, jessie, woody — global/constants.nix:106-117):
  assertion `pathExists secrets/common/ssh/<h>/ssh.pub` ("missing committed
  pub for ${h}"), and `services.openssh.knownHosts.<h>` entry with
  `hostNames = [ <name> <mesh ip> (+ ygg addr if harvested) ]`,
  `publicKey = lib.fileContents secrets/common/ssh/<h>/ssh.pub` — public keys
  live as *committed plaintext* (verified present for all five builder hosts:
  buzz, jessie, mrpotatohead, pricklepants, woody).
- `services.openssh.hostKeys` switches to an ed25519 key served from
  `config.sops.secrets."ssh.key".path` — **only under
  `mkIf (config.sops.secrets ? "ssh.key")`** (ssh-identities.nix:22-29), i.e.
  behind the presence of that keyed secret in the host's own sops file. The
  provisioning path is `scripts/publish-host-keys.py`: read
  `/etc/ssh/ssh_host_ed25519_key` on the live host over SSH (sudo), write the
  matching pub into `secrets/common/ssh/<host>/ssh.pub` and the priv as
  `ssh.key` into `secrets/hosts/<host>/secrets.yaml` (age recipients
  preserved via a temp .sops.yaml).
- **Repo state 2026-10-17: no `secrets/hosts/*/secrets.yaml` contains an
  `ssh.key:` key** (10 host files grep'd) — so every host is still on the
  default generated `/etc/ssh/ssh_host_ed25519_key` path; the sops-hostkey
  pipeline exists, is wired, but is not yet activated fleet-wide. On
  impermanence hosts the default key path must persist (`/etc/ssh` in
  `impermanence-persistence.md`'s must-list).

## The dialect: `rate_limiting_avoidance.nix` — exact mechanism

The filename promises rate-limit immunity; what the 20-line file actually does
is **token delivery**:

```
nix.extraOptions = "!include ${config.sops.secrets.nixAccessTokens.path}";
sops.secrets.nixAccessTokens = {
  mode = "0440";
  group = config.users.groups.keys.name;
};
```

- The sops secret `nixAccessTokens` (default shared sopsFile
  `secrets/shared.yaml` via `modules/common/sops.nix:8`; key verified present
  at `shared.yaml:7`) decrypts to `/run/secrets/nixAccessTokens`,
  mode 0440 root:keys.
- The rendered file's content is nix.conf lines (name implies
  `access-tokens = github.com=…`; plaintext is secret, the mechanism is not)
  included into nix daemon+client config via the `!include` directive — nix
  template-parse loop that skips a missing include file
  (`sources/github-rate-limits.md`, libutil/configuration.cc).
- What this buys, per upstream source: Nix's `github:` fetcher resolves
  branch refs on **api.github.com** (`repos/<o>/<r>/commits/<ref>`) — REST API,
  60 req/h **per IP** unauthenticated vs 5000/h with a PAT
  (`sources/github-rate-limits.md`). Tarball bytes themselves come from
  `github.com/...archive/<rev>.tar.gz` → `codeload.github.com` and are *not*
  the limiter (nix deliberately picks the non-API URL when no token).
- So is this enough? Scale math: autoUpgrade runs hourly with `--refresh`
  (flag upstream adds for flake mode, `tasks/auto-upgrade.nix:217-229`) and
  the repo's flake.lock locks **57 github-typed inputs**. Per refresh a host
  re-resolves the unlocked branch-ref inputs: the root `github:j340m3/nixos`
  ref (~1 API call) plus any non-followed branch inputs and their own
  unlocked refs — roughly a handful, not 57, thanks to `follows` deduping
  nixpkgs chains (flake-lock nodes and follows list: `flake.nix:14-77`).
  So hourly autoUpgrade alone (~ up to 10 hosts, most on distinct VPS IPs:
  Ionos/Hetzner/netcup ranges in constants.nix endpoints) never trips 60/h
  *per IP*. The bucket that actually overflows is a **shared-IP source**:
  home-LAN hosts (woody, lenny, rex behind one residential IP) plus every
  interactive rebuild + the desktop's own updates, and bursts from CI/GitHub
  Actions sharing the token. With the token the ceiling becomes 5 000/h per
  *token* instead of per-IP 60/h, and both refs and tarballs flow through it.
  No retry loop, no mirror, no cache proxy — matches the current upstream
  recommendation (`access-tokens` in nix.conf from a no-scope PAT,
  `sources/github-rate-limits.md`).
- Token hygiene: mode 0440 with group `keys` — a nixpkgs-core system group
  (declared in `system/boot/systemd.nix`, `users.groups.keys`) that sops-nix
  conventions ride on for root-adjacent-but-not-root readability. The daemon
  runs as root, so the practical win is consistency with the fleet's other
  sops usage (cf. `concepts/sops-nix.md`), not a hard requirement. No token
  in git; rotate through the shared sops file (`rotate-secrets.py` flow).

## Locale / console / timezone (`modules/common/locale.nix`, `domain.nix`)

`time.timeZone = "Europe/Berlin"`, `i18n.defaultLocale = "de_DE.UTF-8"`, all
nine descriptive `i18n.extraLocaleSettings` LC_* pinned de_DE.UTF-8, console
`keyMap = "de"` — every line `lib.mkDefault`, so a single host overrides with
a bare assignment. `domain.nix` is a 9-line file setting exactly one option:
`networking.domain = "hosts.kauderwels.ch"`. Upstream meaning
(`sources/nixpkgs-users-groups.md`): it only populates `networking.fqdn`
(`<hostName>.hosts.kauderwels.ch`, consumed FQDN-preferring); it does **not**
point resolver search domains (`networking.search`) — upstream explicitly
warns domain "is not configured for DNS resolution purposes". Identity and
DNS stay decoupled: actual name resolution over the mesh is nebula-DNS /
lighthouse-hosting (`concepts/nebula-mesh.md`).

## Memory-pressure plumbing (`modules/common/zram.nix` + `mem.nix.commonMem`)

`zram.nix` (imported by default): `zramSwap.enable` mkDefault true,
`algorithm = lz4` (fast-over-zstd on small-CPU hosts), `memoryPercent = 75`
(above upstream default 50, `sources/nixpkgs-zram-earlyoom-modules.md`), and a
sysctl block tuned for zram-only swap: `vm.swappiness 180`,
`watermark_boost_factor 0`, `watermark_scale_factor 125`, `page-cluster 0`,
`dirty_background_ratio 1`, `dirty_ratio 50`, `vfs_cache_pressure 500`
(community zram numbers as catalogued in `concepts/ram-footprint.md`). A
module-local `writebackPartition` option (empty default) feeds zram's
`writebackDevice` when set — currently no host sets it. Upstream consequences
worth knowing: zram + no userspace OOM watcher is the exact pairing the wiki
warns about (kernel OOM fires late behind a hard-capacity RAM device), and
jessie's 4 G tmpfs-root incident is the fleet's lived example of that shape —
cross-ref `concepts/disko-provisioning.md`, `concepts/game-servers-stack.md`.

`commonMem` (`modules/common/mem.nix`, enabled **only** on pricklepants at
`hosts/headless/pricklepants/default.nix:260`; jessie deliberately excluded —
its java/bedrock caps live in game-servers-stack) is three parts:

- earlyoom: thresholds 8 % free mem / 5 % free swap, `reportInterval = 0`,
  D-Bus notifications on, and `--prefer`/`--avoid` basename regexes (anchored
  `(^|/)(...)$`): kill-first vaultwarden/minetest/java; never-kill bash,
  mosh-server, sshd, systemd, systemd-logind, systemd-udevd, tmux (client +
  server), nix-daemon, nix, nebula — "a missed entry here is a locked-out
  host". Upstream semantics (`sources/nixpkgs-zram-earlyoom-modules.md`):
  SIGTERM at threshold, SIGKILL at half-threshold unless explicit kill
  thresholds are set — contradicts the mem.nix:61-63 in-code claim, see the
  CONTRADICTION block below.
- Sysctl dup: same six keys as zram.nix but as **mkForce** (vs zram.nix's
  mkDefault) — so on a commonMem host mem.nix's values win where both modules
  name the same key; and mem.nix omits `dirty_ratio` (stays at zram's 50).
- Per-service `MemoryHigh`/`MemoryMax` ceilings as **mkDefault**
  (nix-daemon 800M/1G, vaultwarden 300M/400M, minetest-server 400M/512M,
  nebula@mesh 100M/128M, nginx 150M/200M — mem.nix:106-127): soft throttle then
  hard cgroup-OOM "inside one service instead of an unbounded kill across the
  machine" (comment mem.nix:96-101). Soft-vs-hard semantics:
  `sources/systemd-resource-control-man.md`.
- Fleet-wide complement (not commonMem-gated): `update.nix:132-135` gives
  nix-daemon the same 800M/1G cap, and `update.nix:209-219` drops it into a
  purpose-built `anti-hungry.slice` — CPUQuota 50 %, MemoryHigh 50 %,
  MemoryMax 75 %, MemorySwapMax 50 %, MemoryZSwapMax 50 %, with
  `daemonIOSchedClass`/`daemonCPUSchedPolicy` "idle" — an I/O/CPU/RAM damper
  around builds so an hourly rebuild can't starve a small host.
  `systemd.oomd.*` stays commented out (update.nix:222-227), and since
  nixpkgs decides all three oomd slice-enables default false
  (`sources/nixpkgs-zram-earlyoom-modules.md`), the fleet's effective OOM
  posture is **earlyoom where commonMem is on, MemoryMax ceilings +
  anti-hungry everywhere**.

## Resource-rationing plumbing (`update.nix`, non-rollover pieces)

Everything here already documented elsewhere except the pointed bits:

- `systemd.settings.Manager.DefaultLimitNOFILE = "4096:1048576"`
  (update.nix:231, "BUGFIX: Too many open files") — the systemd-service-side
  nofile complement to ulimit.nix (see below).
- `security.pam.loginLimits` in `ulimit.nix`: domain `*`, nofile soft 65536 /
  hard 1048576 for shells — upstream notes limits.conf does NOT apply to
  systemd services, which is why both knobs exist
  (`sources/nixpkgs-users-groups.md` PAM section).
- `nix.max-silent-time = 120 min` (update.nix:171-175) so slow remote/local
  builds don't get the daemon killed mid-job; `daemonIOSchedClass =
  "idle"`, `daemonCPUSchedPolicy = "idle"`; `NIX_REMOTE = "daemon"` forced even
  for root-shells (update.nix:131).
- Substituters + trusted keys: cache.nixos.org, cache.kauderwels.ch,
  nix-community.cachix.org, cache.chaotic.cx, `auto-optimise-store`,
  `max-jobs/cores 1`, min-free 2 G / max-free 3 G — store side told in
  `concepts/nix-store-disk-control.md`.
- Comin-parked gitops alternative (`services.comin`, off unless
  `useComin`) — `concepts/nixos-rollout-automation.md`.
- `notify-telegram@` template unit with the `onFailure` wire for
  nixos-upgrade — same page.
- `system.stateVersion` is *not* set by common (hosts carry their own;
  bootstrap pins 25.05, matching the disko-image story in
  `concepts/disko-provisioning.md`).

## User layer: who logs in and who they are

- `users/donquezz.nix` (imported by modules/common ⇒ present on every
  common-importing host **and** by bootstrap directly): isNormalUser, uid
  **1003**, home /home/donquezz, description "Jerome (DonQuezz)", extraGroups
  wheel + networkmanager, yescrypt `hashedPassword` committed,
  **8 ed25519 authorizedKeys** (labelled jerome@DESKTOP, jeromeb@nixos,
  Termius, jeromeb@woody…) — declared keys are admins on any machine they
  touch. Keys render to `/etc/ssh/authorized_keys.d/donquezz` (declarative
  path, `sources/nixpkgs-ssh-module.md`). Fixed uid = the declarative
  "machine account" style (`sources/nixpkgs-users-groups.md`) — idempotent
  across rebuilds, survives /var/lib/userdb churn on impermanence guests.
- `users/jeromeb.nix` — NOT in common; imported per desktop host: uid 1001,  `shell = pkgs.zsh` + `programs.zsh.enable`, `services.yubikey-agent`,
  libfido2 udev, home-manager wiring (`backupFileExtension = "hmbackup"`,
  `extraSpecialArgs = { inherit inputs; }`, per HM NixOS-module defaults in
  `sources/nixpkgs-users-groups.md`), plus a personal rclone/Filen mount
  (`/mnt/filen/users/jeromeb`) driven by a user-scoped sops secret
  `filen/jeromeb.conf`, and `users.groups.users.gid = 100` pinned.
- Neither account is passwordless-sudo: `security.sudo.wheelNeedsPassword`
  defaults true (nixpkgs sudo.nix), and hashes are committed for access —
  keys log in, passwords authorise.

## What a pure-baseline host actually gets (`hosts/headless/bootstrap/default.nix`)

bootstrap is the *small* counterexample to modules/common — it imports **only**
disko + sops-nix + users/donquezz.nix and then re-derives its own baseline:

- boot: kernel params `audit=0` + `net.ifnames=0` (VPS-nic-friendly),
  systemd-initrd with zstd `-19 -T0` compression, grub on `/dev/vda`
  (`default = "saved"`, skipped for containers via `!config.boot.isContainer`),
  `boot.tmp.cleanOnBoot`.
- Storage: disko GPT (1 M EF02 grub + 512 M ESP + root btrfs compress=lzo
  nosuid nodev), `disko.enableConfig = false` + hand-written `fileSystems.*`
  (comment explains GPT-name fragility — cross-ref
  `concepts/disko-provisioning.md`), `btrfs.autoScrub weekly`, bees dedupe
  `hashTableSizeMB 64 --loadavg-target 5.0`, and a **real 1 G swapfile**
  `swapDevices = [ { device = "/swapfile"; size = 1024; } ]` — disk swap next
  to no modules/common (zram off by absence), plus commented-out future
  swapspace config. State: `system.stateVersion 25.05`.
- Net: systemd-networkd with `networkConfig.DHCP yes` on eth0,
  `services.resolved.enable = false`, `networking.useDHCP = false`,
  `networking.nameservers = [ 1.1.1.1 ]`, firewall disabled, hostName
  `bootstrap` mkDefault.
- SSH: openssh with ports = `[ constants.sshPort ]` mkDefault (42069) but
  **PasswordAuthentication / PermitRootLogin deliberately commented out** —
  rescue-only doc comment ("use this password to adjust network config on
  serial console"). No fail2ban, no endlessh, no AllowGroups.
- Logging: `services.journald.settings.Journal Storage = "volatile"`,
  RuntimeMaxUse 32M (`lib.mkDefault` since 2026-10-18 — the plain value
  collided with logging.nix's plain 64M and broke buzz's eval; on a host
  importing both, 64M wins), ForwardToSyslog false, plus tmpfiles
  `R /var/log/journal` — "recovery host, ships no logs" (contrast post-provision
  hosts which get modules/logging.nix → loghost).
- Packages: **only git** (needed to fetch the flake; contract with
  autoUpgrade story).

This is where "baseline" ends: the OS plumbing, not the fleet glue. Hosts
join the real baseline only by importing `modules/common`.

## Traps

- `vm.swappiness 180` appears **three times** with three priorities
  (zram.nix mkDefault, mem.nix mkForce, hosts relying on both) — greppability
  win, conflict risk if one is edited and the other forgotten: mem.nix only
  *forces* inside `commonMem.enable`, so hosts with commonMem off but zram on
  run the mkDefault pair; editing the wrong one stays invisible on
  commonMem hosts.
- `sshd` port appears in THREE independent places that must stay in sync:
  ssh.nix port list, firewall hole, nebula inbound (all via
  `constants.sshPort`, so edit constants only); plus distributed-builds.nix
  SSH-config writes `Port ${toString constants.sshPort}` (its own dial-side
  spelling — `modules/common/distributed-builds.nix:10`).
- `endlessh` on port 22 makes "is this host's SSH on 22?" diagnostics lie:
  anything connecting to 22 meets the tarpit, not sshd. fail2ban's auto sshd
  jail tracks `services.openssh.ports` (42069) via the nixpkgs module
  (`sources/nixpkgs-ssh-module.md`), so its ban logic points at the real
  port — tarpit traffic on 22 is deliberately *not* banned (tarpitting IS
  the response).
- The `ssh.key` sops path in ssh-identities is a convention, not current
  state: committing a pub under `secrets/common/ssh/<h>/` satisfies the
  assertion while the host still *generates* its default key until the priv
  also lands in that host's sops file (two-step onboarding, one script:
  publish-host-keys.py).
- `AuthenticationMethods = "publickey"` is whitespace-tolerant but
  case-exact — freeform `settings` typos are caught at build time by the
  module's `sshd -G -T` check, not at runtime.
- `nixpkgs.config.permittedInsecurePackages` in common/default is
  package-name-matched globally: raising radicle here un-marks
  `radicle-node-1.10.3` wherever hosts consume radicle (radicle-seed is
  jessie-service layer).

## Agent pointer: `/etc/nixos/AGENT.md` (`modules/common/agent-md.nix`)

`environment.etc."nixos/AGENT.md".text` (module in `default.nix` since
2026-10-19): every common-importing host ships an AGENT.md into the leftover
`/etc/nixos` dir telling coding agents it is scaffolding, not the source —
never edit/build/commit there; `https://github.com/j340m3/nixos` is the source
of builds, changes land through the repo's rollout (cf.
`concepts/nixos-rollout-automation.md`), no local `nixos-rebuild` against
auto-upgraded state. Rendered by `environment.etc` at activation, so it
reappears after reboots on impermanence hosts too.

> CONTRADICTION: `modules/common/mem.nix:61-63` in-file comment claims earlyoom
> "goes straight to SIGKILL" at the threshold; with no
> `freeMemKillThreshold`/`freeSwapKillThreshold` set, the nixpkgs module
> renders TERM-at-threshold / KILL-at-half-of-threshold
> (`sources/nixpkgs-zram-earlyoom-modules.md`, earlyoom `-m`/`-s` two-values
> semantics). Effect: one extra levee before the kill, not an error — but the
> comment describes different behavior than the config implements.

