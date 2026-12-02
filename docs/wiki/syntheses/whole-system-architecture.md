# Whole-system architecture: how NixOS works × how this fleet connects

current (researched 2026-10-17, waves 1–3). This page is the map of maps: every
claim cites a `concepts/` (c.) or `sources/` (s.) page — read those for detail.

## 1. The gears: how 900 lines of flake become 12 running systems

1. **Input graph** (c. nixos-flakes-module-system): 17 inputs; `nixpkgs`
   shallow unstable + master; every service input `follows` nixpkgs *except*
   chaotic (Nyx cache rule). The lock is **floating** — `flake.lock` is
   gitignored and a rebuild of `github:j340m3/nixos` re-resolves the branch
   (s. nix-release-cadence). Consequence: an upstream insecure-package marker
   (radicle, s. radicle) flips from dormant to load-bearing without any repo
   commit.
2. **Host discovery** (c. nixos-flakes-module-system): `builtins.readDir` over
   `hosts/{graphical,headless}` × `nixosSystem` ⇒ one
   `nixosConfigurations.<name>`, fed `specialArgs = { inputs, constants }`
   where `constants = import global/constants.nix` — the single source of
   truth for mesh addresses, lighthouses, ports, builders (which members read
   directly as `constants.host.<name>`).
3. **Module composition**: each `hosts/<class>/<name>/default.nix` imports its
   numbered `modules/*.nix` set; every module is a plain NixOS module wrapping
   nixpkgs service options — the priority ladder is understood: plain beats
   mkDefault; mkForce is used sparingly, e.g. jessie's `max-jobs = mkForce 1`
   (c. nixos-flakes-module-system §traps).
4. **granularity of "a program"**: services.* options as documented in the s.
   pages; each module resolves to the nixpkgs module → `systemd.units`, users, firewall
   rules, sops secret files, paths under /run/secrets. Nearly everything rides
   upstream nixpkgs modules; hand-rolls exist only where nixpkgs lacks the
   service (bedrock → podman container; rnsd — where the repo's hand-rolled
   rule is still *more correct* than the upstream module, c. fleet-misc-services).

## 2. The place a program plugs in (repeat through the whole fleet)

For any `services.x` the connect-story is always the same five hooks:

| hook | mechanism | everywhere-else example |
|---|---|---|
| svc | `services.<x>.*` options | c. web-services-stack §per-service |
| secrets | `sops.secrets` → /run/secrets → option/`environmentFile` | c. sops-nix |
| proxy | `security.acme.certs` + nginx `useACMEHost` | c. acme-tls |
| exposure | firewall `allowedTCPPorts` / mesh-only address | c. nebula-mesh §firewall |
| backups+alerts | borg job or postgresBackup; failure → `notify-telegram@` | c. backup-stack, observability-stack |

## 3. The physical layer: what actually runs where (2026-10-17)

| host | role | notes |
|---|---|---|
| pricklepants | vaultwarden, luanti/minetest, WG server, remote-builder, yggdrasil, **mesh DNS (serve_dns)** | only host with full commonMem earlyoom rig |
| jessie | Paper (minecraft-java, uncommitted module), bedrock (itzg/podman), radicle seed, WG server, persistence | 1 core/1.8 GB, OOM-guarded java unit |
| mrpotatohead | nextcloud (+WG, hardening, disko LVM/btrfs) | **currently impersonates buzz on nebula** (c. encrypted-blob-forensics) |
| buzz | nextcloud, dnsdist-“pihole”, WG server, remote-builder | offline/unreached since ~2026-07; repair ordering in c. mesh-identity-conflicts |
| woody | observability core: prometheus+grafana+fritz-exporter (+zabbix web+agent), immich, paperless, harmonia cache, borg-server (append-only), loghost receiver, NFS-fee, reticulum, mosquitto; KDE via xrdp only (no display manager) | c. observability-stack, desktop-home-manager-stack |
| zurg | thinkpad P51 gaming/llm: steam+gamescope, ollama (CUDA), fprintd, NVIDIA legacy_580 + zen kernel; GNOME+Hyprland | c. hardware-edge-stack |
| lenny | thinkpad x230, xfce, full HM | |
| rex | work-ish vbox guest: k3s experiment, rclone installs (via google-drive.nix misnomer), xfce | k3s flagged for deletion (c. fleet-misc-services) |
| sid | NixOS-WSL workbox, NVIDIA via CDI recipe | c. hardware-edge-stack |
| slinky | Clockwork uConsole (rpi4 kernel override, sddm autologin, wifi profiles) | c. hardware-edge-stack |
| bootstrap(-impermanent) | disko.io-only provisioning targets, no services | c. disko-provisioning |

## 4. The connective tissue (substrate)

- **Nebula 10.0.0.0/24** — cert-based overlay; `constants.host.*.ip` feed
  `static_host_map`; per-host cert+key rotate via `scripts/rotate-secrets.py
  nebula-cert` (s. sops, c. nebula-mesh). Identity uniqueness lives at the
  CA/VPN-IP level, so the duplicate-`buzz` incident had no crypto alarm —
  repair ordering in c. mesh-identity-conflicts.
- **yggdrasil 200::/7** — sidecar overlay for unsupported/backup paths;
  ingress via `constants.host.*.ygg` pins (c. yggdrasil-overlay).
- **wireguard** — legacy 3-server overlay (buzz/jessie/pricklepants) from
  `global/wireguard-peers.json`, peers complete with CIDR allocation and
  revocation by rebuild (c. wireguard-peers-json).
- **ssh** — port 42069 everywhere, rootless, `remotebuild` + `donquezz`;
  distributed nix builds over the mesh with `trusted-users` and 6-second
  ConnectTimeout (s. nix-manual-distributed-builds, c. nixos-rollout-automation).
- **DNS** — public DoT+`53` via dnsdist on buzz; internal mesh DNS via
  nebula serve_dns on pricklepants (nebula.dns setting).
- **TLS** — ACME webroot, SAN-cert model, group=nginx; NO DNS-01 anywhere —
  which constrains which domains can get certs (c. acme-tls).
- **Certificates-as-backup** — user auth keys are flat rbw entries
  (`age-key-nixos`), host keys via ssh→age; the whole sops story is
  c. sops-nix with forensic readout c. encrypted-blob-forensics.

## 5. The heartbeat: what runs nightly/hourly

- `system.autoUpgrade` hourly at :45 (+jitter) against the floating lock;
  reboot only inside 22:00–08:00 (s. nixpkgs-autoupgrade-module).
- upgrade-related units arm via `nixos-upgrade-health` + guard file; **known
  bug**: its rollback line uses a positional verb nixos-rebuild-ng rejects
  (c. nixos-generations-activation) — fix queued.
- failures surface **only** through `notify-telegram@<unit>`; no alertmanager,
  no cross-host scraping (c. observability-stack).
- data off-host nightly: borg → woody (4 append-only repos, never pruned),
  postgres dumps → Filen via rclone, rsyslog → woody → Synology
  (c. backup-stack, observability-stack).

## 6. Watchlist (every entry cites its page)

1. ~~`nixos-rebuild rollback` → `--rollback switch` in upgradeHealth~~
   **fixed 2026-10-18** (`modules/common/upgradeHealth.nix:100`, forensic
   trail in c. nixos-generations-activation).
2. mesh identity repair order for mrp/buzz clone (c. mesh-identity-conflicts).
3. ~~dnsdist cert renewal restart gap~~ **fixed 2026-10-18**
   (`modules/pihole.nix` → `reloadServices = [ "dnsdist.service" ]`;
   upstream renamed the option — restartUnits no longer exists, c. acme-tls
   §Reload).
4. ~~harmonia TLS :5000 vs substituter :443 drift~~ **fixed 2026-10-18**
   (URL :5000 + direct daemon instead of zombie socket; c. fleet-misc-services).
5. ~~borg repos grow unbounded (no prune)~~ **fixed 2026-10-18**
   (`borg-prune` + timer on woody, c. backup-stack).
6. ~~HOSTS.md staleness incl. vaultwarden+buzz roles~~ **fixed 2026-10-18**
   (rows corrected; c. web-services-stack).
7. ~~dual nextcloud mrp+buzz governance~~ **fixed 2026-10-18** — buzz's `modules/nextcloud.nix` import commented out (c. web-services-stack).
8. radicle insecure-permit load-bearing at next lock bump — **accepted
   2026-10-18**: public-repo seed use is the intent, permits stay
   (flake.nix + modules/common + home; c. fleet-misc-services).
9. ~~dead weight: k3s, home/kde/**, modules/fonts.nix, google-drive.nix
   misnomer~~ **deleted 2026-10-18** (incl. the plasma-manager flake input;
   rex imports cleaned; c. fleet-misc-services, desktop-home-manager-stack).
10. ~~sid WSL: docker CDI settings inert without `docker.enable`~~
    **fixed 2026-10-18** — inert stanza deleted, kept CDI generator for a
    future enable (c. hardware-edge-stack).
11. ~~no alertmanager / no cross-host scraping alerts~~
    **accepted 2026-10-18**: staying telegram-only (`notify-telegram@`
    covers the incident classes that have actually bitten; trend
    monitoring = "when it hurts"). Design space already filed:
    c. decentralized-monitoring, syntheses/neglect-detection-options.
12. ~~buzz does not eval (RuntimeMaxUse plain-vs-plain 32M bootstrap vs 64M
    logging)~~ **fixed 2026-10-18**: bootstrap/bootstrap-impermanent now set
    `RuntimeMaxUse = lib.mkDefault "32M"` — buzz evals again, resolves to
    64M (logging's plain value wins), pure bootstrap hosts still 32M.

## 7. Question→page finding aid

- "why does X live on host Y?" → c. web-services-stack / fleet-misc-services
- "how do I add a peer/host/secret?" → c. wireguard-peers-json / sops-nix /
  disko-provisioning + ADR-0003
- "what happens when a rebuild breaks the mesh?" → c. nixos-rollout-automation
  + c. mesh-identity-conflicts
- "why is generation N bad?" → c. nixos-generations-activation
- "what does host foo get at baseline?" → c. host-baseline
