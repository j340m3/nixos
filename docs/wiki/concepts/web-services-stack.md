---
status: current (researched 2026-10-17)
sources: repo modules/nextcloud.nix, vaultwarden.nix, pihole.nix, immich.nix, paperless.nix + hosts/headless/{mrpotatohead,buzz,pricklepants}, hosts/graphical/woody + sources/nixpkgs-nextcloud-module.md, nixpkgs-vaultwarden-module.md, nixpkgs-pihole-ftl-module.md, nixpkgs-immich-module.md, nixpkgs-paperless-module.md
---

# The public web services stack (as NixOS modules)

Fleet-wide picture, verified against the host files **as of 2026-10-17**. All public services live on kauderwels.ch subdomains of Ionos VPSes; `modules/common/domain.nix` sets `networking.domain = "hosts.kauderwels.ch"` (host suffix for the machines themselves, unrelated to the web vhosts).

## Where each service runs *right now* (import graph, not HOSTS.md)

| Service | Host | Public? | Ports | Reverse proxy |
|---|---|---|---|---|
| nextcloud | **mrpotatohead** (`hosts/headless/mrpotatohead/default.nix:24`) and **buzz** (`hosts/headless/buzz/default.nix:32`) | public (80/443) | nginx 443 → php-fpm pool | nginx, module-built vhost for nextcloud.kauderwels.ch; partner vhost files.dabergmann.de proxies to it (`proxyWebsockets=true`) |
| vaultwarden | **pricklepants** (`hosts/headless/pricklepants/default.nix:21`) — moved off buzz | public (80/443) | nginx → Rocket `127.0.0.1:8222` | hand-rolled vhost, `enableACME`, `X-Real-IP` set unconditionally for fail2ban |
| "pihole" = **dnsdist** family-DNS | **buzz** (`hosts/headless/buzz/default.nix:36`, module `modules/pihole.nix`) | public (53 udp+tcp, 853 tcp for DoT) | none — dnsdist *is* the server | nginx only serves the ACME challenge vhost dns.kauderwels.ch; **no services.pihole option is used anywhere** |
| immich | **woody** (`hosts/graphical/woody/default.nix:39`) | LAN + nebula mesh, not public | direct: immich-server `::`, port 2283 (firewall + nebula inbound) | none (raw port access) |
| paperless | **woody** (`hosts/graphical/woody/default.nix:40`) | LAN + nebula mesh | direct `0.0.0.0:28981` | none |

`HOSTS.md` lags **three ways** as of today: it still says buzz runs vaultwarden (HOSTS.md:17 and :60 — repo file) while the real state is buzz = nextcloud + dnsdist; pricklepants' entry (HOSTS.md:20/:76) omits vaultwarden entirely even though `vaultwarden.service` was confirmed running there 2026-10-17; woody's entries (HOSTS.md:13/:43) omit immich and paperless while listing Home Assistant, which is disabled in the host file (`services.home-assistant.enable = false;`).

## Per-service wiring (option names the repo sets)

### nextcloud — `services.nextcloud` (upstream module, single instance)

- module flags: `enable`, `home = /mnt/filen/services/nextcloud` (data lives on an **rclone‑Filen** mount), `hostName`, `package = pkgs.nextcloud35` (manually incremented “with every major upgrade” — matches upstream pinning policy where default rises with stateVersion to nextcloud35 on 26.11), `database.createLocally = true` (→ local **PostgreSQL**, socket auth; assertion `dbpassFile == null` holds), `configureRedis = true`, `maxUploadSize = "1G"`, `secretFile = sops path` (JSON merged into config.php via `LoadCredential`), `https = true`, `autoUpdateApps`, `extraApps` from the packaged nixpkgs app set (calendar, contacts, notes, onlyoffice, tasks, cookbook, phonetrack, qownnotesapi).
- nginx/php-fpm: supplied by the module itself (vhost keyed by hostName); the repo adds partner vhost files.dabergmann.de; `phpOptions."opcache.interned_strings_buffer" = 16` (upstream default 8).
- settings: `overwriteProtocol = "https"`, `default_phone_region = "DE"`, `trusted_domains = [nextcloud.kauderwels.ch, files.dabergmann.de]`.
- DB + backups: `services.postgresqlBackup` to `/mnt/filen/services/postgres/backups/<host>` via `modules/common/postgresBackup.nix` (shared by nextcloud + immich hosts), nightly 01:15.
- get-ops oddities: a custom tmpfiles-resetup unit re-probes the rclone Filen mount before `nextcloud-setup` (Restart=on-failure), and a `nextcloud-setup.postStart` hook REINDEXes + refreshes the postgres collation version whenever glibc changes in flake.lock (collation mismatch fix), fail2ban nextcloud jail scrapes syslog for login-failures.
- secrets: `sops.secrets."nextcloud/secrets.json"` (whole-file, `key = ""`) → `secretFile`; `nextcloud-admin-pass` (yaml) → `/etc/nextcloud-admin-pass` → `config.adminpassFile`; `filen/nextcloud.conf` (ini) → rclone mount config + restartUnits into the resetup unit. Vault: secrets/services/nextcloud/.

### vaultwarden — `services.vaultwarden`

- Upstream module options used: `enable`, `config = { ROCKET_ADDRESS = "127.0.0.1"; ROCKET_PORT = 8222; DOMAIN = ...; SIGNUPS_ALLOWED = false; INVITATIONS_ALLOWED = false; }`, `backupDir = /var/backup/vaultwarden` — the generated `vaultwarden.env` is EnvironmentFile; **no `environmentFile` is set**, i.e. everything in `config` sits in the Nix store (fine at present: all values are non-secret; setting `ADMIN_TOKEN` would have to go via environmentFile).
- The long comment block in `modules/vaultwarden.nix:24-45` documents the 1.37.3 signup-flag semantics verified against the binary (`SIGNUPS_ALLOWED` alone doesn't flip the UI hint; `(mail_enabled || !invitations_allowed)` also required) — reflected upstream conceptually, source: sources/nixpkgs-vaultwarden-module.md.
- backupDir wires `backup-vaultwarden.service` + timer 23:00 (sqlite backend, assertion satisfied); bots borgbackup on pricklepants additionally snapshots `/var/lib/vaultwarden` daily (`services.borgbackup.jobs.pricklepants.paths`).
- `mem.nix` gives commonMem hosts a MemoryMax ceiling on vaultwarden specifically (“a crashed vaultwarden is recoverable, sshd is not”); fail2ban jail with **journal sidebar hack**: shipped filter can't match journal lines so `filter.d/vaultwarden.local` re-anchors the regex on `_SYSTEMD_UNIT=vaultwarden.service`, port 443 only, maxretry 5 (family friendliness).

### “pihole” — actually `services.dnsdist` (no Pi-hole at all)

- `modules/pihole.nix` runs **dnsdist**: `addLocal('[::]:53')`, `addTLSLocal(...)` on **853** with the dns.kauderwels.ch ACME cert (`config.security.acme.certs.${domainName}.directory`), upstream = DoT dns3.digitalcourage.de + FFMUC fallback, packet cache 100000, and a family-filter table of `addAction(RegexRule(...), SpoofAction(...))` rules rewriting Google Family Link / Microsoft Family / Apple Screen Time domains.
- Firewall: 53 udp+tcp and 853 tcp public; ACL `setACL('0.0.0.0/0','[::]/0')` = **anyone on the internet can use this resolver** (open forwarder; amplification/tunneling exposure on a public VPS — the module that would do DNS-tunnel experiments, `modules/dns-tunnel.nix`, is commented out in pricklepants).
- Upstream now ships native `services.pihole-ftl` + `services.pihole-web` (Pi-hole v6 FTL, config via pihole.toml `settings`, list/block options; FTL 6.x RCE fixes 6.6/6.6.1, nixpkgs at 6.7/6.7.1) — the repo predates it; switching would replace dnsdist, source: sources/nixpkgs-pihole-ftl-module.md. (An `services.adguardhome` variant is commented out in the same module.)

### immich — `services.immich` on woody

- `host = "::"` (= listen on all interfaces, documented upstream trick), `port = 2283`, `machine-learning.enable = true` (immich-machine-learning also installed as a systemPackage), `redis.enable = true`, `database.createDB = true` (both are module defaults anyway), `accelerationDevices = null` (all devices; user added to `video`/`render` groups), `mediaLocation = /mnt/nas/immich`.
- No `secretsFile` — legal because the DB rides the default **postgres unix socket** (upstream assertion: secretsFile required only for non-socket DBs); a commented `config.vaultix.secrets.immich.path` shows a planned vaultix migration (migration of sops-nix).
- Data on an rclone **SFTP** mount of the Synology (`bergmannnas.fritz.box`, config statically rendered at `/etc/rclone-mnt.conf` — NOT sops on this host): `vfs-cache-mode=full`, automount, and `immich-server.service` `after` the mount.
- Reachability: firewall open on both `nebula.mesh` iface (`networking.firewall.interfaces."nebula.mesh".allowedTCPPorts`, port in the nebula ACL inbound) **and** the main firewall — so it is exposed to whatever LAN woody sits on, not just the mesh.

### paperless — `services.paperless` on woody

- `enable`, `passwordFile` (sops → `/etc/paperless-admin-pass`), `configureTika = true`, `database.createLocally = true` (postgres), `dataDir = /mnt/nas/paperless` (rclone SFTP NAS mount like immich), `port = 28981`, `address = "0.0.0.0"`, settings `PAPERLESS_TASK_WORKERS = 1`, `PAPERLESS_THREADS_PER_WORKER = 2`, `PAPERLESS_OCR_LANGUAGE = "deu+eng"` (backend recompile pitfall → sources/nixpkgs-paperless-module.md).
- Firewall/nebula opened for 28981 like immich. Note the copy-paste condition in `modules/paperless.nix:47` — the nebula inbound rule is gated on `services.immich.enable`, so the nebula hole for paperless silently depends on immich being enabled.
- No sops secret for immich host at all; secrets/services/immich only holds `rclone.ini` (currently unused by the module).

## Reverse-proxy topology summary

- nginx lives only on the public VPSes; the mesh endpoints (woody's immich/paperless) are reached directly by port.
- One cert name = one vhost (module `acme.nix` defaults + per-service certs) — details in concepts/acme-tls.md.
- SSH is uniform on port **42069** (`constants.sshPort` via modules/common/ssh.nix, firewall + nebula inbound allow it, endlessh on 22 as a tarpit), so the public exposure is 42069 (ssh), 80/443 (web), 53/853 (DNS on buzz).

## Governance gaps (fix or accept)

1. **HOSTS.md drift** — see table above; buzz's role switched from “vaultwarden” to “nextcloud + public DNS”, and vaultwarden's new home is undocumented (`vaultwarden.service` on pricklepants confirmed running, ops context 2026-10-17, after “buzz misbehaving”).
2. **~~nextcloud imported by two hosts~~ RESOLVED 2026-10-18** — `modules/nextcloud.nix` import commented out of `hosts/headless/buzz/default.nix` with a note; mrpotatohead (verified by public DNS: both `nextcloud.kauderwels.ch` and `files.dabergmann.de` → 85.214.10.114) is the single canonical instance. Eval-verified: buzz `services.nextcloud.enable = false`, mrp `= true`. If buzz should ever *become* the nextcloud host, revert that one line (and re-point DNS).
3. **dnsdist = open resolver on a VPS** with packet cache and `setACL('0.0.0.0/0')` —acerbated by fixed FTL RCE-style history being irrelevant here, but open resolvers get abused for amplification; an ACL of the family's IPs (or LE-range) would be a one-line change.
4. `paperless.nix`'s nebula inbound gating on `services.immich.enable` and immich+paperless both binding `0.0.0.0` are a loose pair: the LAN exposure is deliberate but undocumented.
