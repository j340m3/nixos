---
status: current (researched 2026-10-17)
sources: repo modules/{harmonia,k3s,radicle-seed,reticulum,google-drive,immich,paperless,loghost,nextcloud,common/postgresBackup}.nix + hosts/{graphical/{woody,rex,zurg},headless/{jessie,mrpotatohead,buzz}} + sources/{harmonia,radicle,reticulum,rclone,nixpkgs-k3s-module}.md
---

# Fleet misc services — harmonia, k3s, radicle seed, reticulum, rclone mounts

The "everything else" slice: one page per leftover service in the fleet, cross-cutting
with `concepts/web-services-stack.md` (public web services), `concepts/backup-stack.md`
(borg + postgres dumps + born-remote media), `concepts/sops-nix.md` (secret shaping) and
`concepts/acme-tls.md` (certificates).

## harmonia — private binary cache on woody

`modules/harmonia.nix`, imported **only by woody** (`hosts/graphical/woody/default.nix:41`).
CC: `sources/harmonia.md` for the module/project internals.

- Wiring: `services.harmonia.cache.enable` + `signKeyPaths = ["/var/lib/secrets/harmonia.secret"]`
  (`modules/harmonia.nix:9-10`) — the sign key is a **manually staged file**, not sops
  (a repo-wide grep for `/var/lib/secrets` only hits this module); the matching public
  half is committed as the substituter key `cache.kauderwels.ch-1:0fswEg…`
  (`modules/common/update.nix:104-108`).
- TLS: harmonia terminates TLS itself with **static wildcard files**
  `/etc/ssl/certs/kauderwels.ch_ssl_certificate_chain.cer` + `_.kauderwels.ch_private_key.key`
  (`modules/harmonia.nix:14-15`), after the ACME path was reverted — woody is not
  reachable from the internet so HTTP-01 failed (commit `fb7388a`, 2026-10-17: "harmonia
  terminates TLS itself … on :5000 again").
- Firewall: 443/80/5000 on the `nebula.mesh` interface, 443-only on `ygg`
  (`modules/harmonia.nix:18-44`, yggdrasil design spec
  `docs/superpowers/specs/2026-10-17-yggdrasil-backup-design.md:91-95`). Nebula inbound
  ACL mirrors the same three ports for the fleet CIDR.
- Consumers: `https://cache.kauderwels.ch:5000` is in every fleet host's substituter list via
  `modules/common/update.nix:100` (port added 2026-10-18; zurg
  (`hosts/graphical/zurg/llm.nix:3-10`) and slinky
  (`hosts/graphical/slinky/local.nix:12-23`) add their own lists on top.

> RESOLVED 2026-10-18 (was: CONTRADICTION / verify-on-host — TLS on :5000 vs :443 substituter):
> two bugs verified live on woody and fixed. (1) URL drift — substituter lacked
> `:5000` while harmonia terminates TLS on the module-default bind `[::]:5000`
> (no `settings.bind` in repo); mesh DNS resolves`cache.kauderwels.ch → 10.0.0.3`,
> so `:443` could never connect. Fix: `update.nix:100` → `...:5000`. (2) Zombie
> socket — systemd does not restart socket units after a config change; woody's
> journal showed the message `harmonia.socket: Unit configuration changed while
> unit was running, and no socket file descriptors are open. Unit not functional
> until restarted.` after **every hourly autoUpgrade** (floating lock ⇒ unit file
> path changes each gen), leaving no actual listener (ss empty, v4/v6 loopback
> refused, jessie→10.0.0.3:5000 TC timeout) and the service had **never started**
> (no journal entries). Fix: `modules/harmonia.nix` disables the socket and starts
> the daemon at boot (`systemd.sockets.harmonia.enable = false` +
> `services.harmonia.wantedBy = multi-user.target` + `requires = mkForce []`).
> Eval-verified: woody toplevel builds, socket off, requires [].
> Activation still needs a woody deploy.

## k3s — deleted 2026-10-18

`modules/k3s.nix` was a single-node `services.k3s` **server** on rex (work VM,
`--debug`, flannel/firewall holes on the nebula interface only, no token,
no manifests, nothing in the fleet consuming the cluster — upstream sizing for
a k3s server is 2c/2GB). Removed with its rex import; the overkill analysis
that motivated it is kept above in git history. Detail of the former wiring:
`sources/nixpkgs-k3s-module.md`.

## radicle-seed — jessie

`modules/radicle-seed.nix`, imported **only by jessie**
(`hosts/headless/jessie/default.nix:34`; a commented-out import sits in
`hosts/headless/buzz/default.nix:37`). CC: `sources/radicle.md`.

- Shape: sops secret `radicle/private` (per-host jessie sopsFile,
  `modules/radicle-seed.nix`) → `LoadCredential` upstream module mechanism;
  public key inline; node listen `[::0]`; `httpd` on + nginx vhost
  `radicle.kauderwels.ch`.
- Units: `radicle-node.service` (port default 8776 — the module's firewall lines all ride
  `config.services.radicle.node.listenPort`) and
  `radicle-httpd.service` (:8080, proxied by the nginx vhost).
- Firewall: **public** 8776 (the seed must be reachable from other rad nodes on the
  internet; a parallel nebula-inbound rule allows the same port inside the mesh,
  `proto = "any"`), plus public + mesh 80/443 since 2026-10-18. `node.openFirewall = true`
  in the module already produces the public 8776 line — the repo duplicates it, harmless.
- Upstream module extras to know (CC `sources/radicle.md`): because
  `httpd.nginx != null`, the module injects
  `settings.node.externalAddresses = ["radicle.kauderwels.ch:8776"]` (and `node.alias`)
  into the generated config.json — that's how the seed advertises itself to other nodes.

> RESOLVED 2026-10-18 (web UI that never worked): the old config pointed
> `httpd.nginx.useACMEHost = "kauderwels.ch"` at a cert name no module issues, and
> `services.nginx.enable` was never set — jessie's closure had **no nginx at all**
> (verified on host: `nginx.service could not be found`, no /var/lib/acme, no 80/443
> listeners). Fixed in `modules/radicle-seed.nix` mirroring the `modules/pihole.nix`
> pattern: `httpd.nginx.enableACME = true` (per-service cert for
> `radicle.kauderwels.ch`, DNS A+AAAA records online and pointing at jessie),
> `services.nginx.enable = true`, `security.acme.certs."radicle.kauderwels.ch".group =
> nginx`, firewall/nebula-inbound 80+443. Eval-verified: jessie toplevel,
> `nginx.enable=true`, cert group, firewall `[22,80,443,1337,8776,25565,42069]`.
> Takes effect on jessie's next deploy (autoUpgrade floats on
> github:j340m3/nixos → needs commit+push). Leap-of-faith ACME on first issuance
> after deploy: check `/var/lib/acme/radicle.kauderwels.ch` + nginx vhost then.
- Insecure-marker period: all three `permittedInsecurePackages` entries
  (`flake.nix:130-132`, `modules/common/default.nix:21-23`, `home/default.nix:19-21`) are
  currently dormant at the lock (radicle-node 1.10.1, no marker there) and **become
  load-bearing after the next flake-lock bump** (insecure from 2026-09-24; version
  1.10.3 already matches the post-bump name; CC `sources/radicle.md`).

## reticulum + lxmf — hand-rolled on woody

`modules/reticulum.nix`, imported **only by woody** (`hosts/graphical/woody/default.nix:35`).
CC: `sources/reticulum.md` for the libs and the optional `services.rnsd`.

- Two hand-rolled units, **`reticulum.service`** (`rnsd --service --verbose`) and
  **`lxmf.service`** (`lxmd --service --verbose`), `Restart = always` every **3s**,
  wanted by multi-user (`modules/reticulum.nix:16-42`). No `User=` → runs **as root**
  (unlike the upstream module's `DynamicUser`), state auto-created under
  `/root/.reticulum` + `/root/.lxmf` (woody is a persistent host, so nothing is lost, but
  there is no explicit state wiring), no hardening, no journald rate limits; upstream
  module also offers identity/identityFile binding and `rnstatus` health checks the
  hand-rolled module lacks — switching is a candidate cleanup since
  `services.rnsd` already exists in the repo's nixpkgs snapshot.
- Libs: `python3.withPackages [ rns lxmf ]` (nixpkgs rns 1.5.0 at the lock; PyPI is
  1.5.7). The commented `pkgs.rns` alternative branch existed because the top-level
  `rns` is a Python application wrapper, equivalent but without lxmf.
- Firewall: UDP **29716 + 42671** open (`reticulum.nix:43-46`) = AutoInterface
  DISCOVERY/DATA ports from RNS source (`sources/reticulum.md`), plus an interface-agnostic
  multicast accept rule (v4+v6, `reticulum.nix:48-51`). Upstream's `services.rnsd`
  doesn't spin up the same ports (27916 — their bug, CC sources/reticulum.md
  `CONTRADICTION` block) and the upstream rule scopes dports whereas the repo's accepts
  multicast on all UDP dports — equivalent intent, extra leeway in the repo's version.

## rclone mounts + "google-drive" module

`modules/google-drive.nix`, imported **only by rex** (`hosts/graphical/rex/default.nix:28`).
CC: `sources/rclone.md` (mechanics + Filen backend). The backup/media *consumers* are
already covered by `concepts/backup-stack.md` and `concepts/web-services-stack.md` —
below is just the module/graph view, not a re-telling.

- **`modules/google-drive.nix` was deleted 2026-10-18** (it was a misnomer +
  no-op: only `environment.systemPackages = [ pkgs.rclone ]` plus a
  commented-out **SFTP** example, no `type = drive` remote or OAuth flow
  anywhere). Consumers install rclone themselves (`modules/nextcloud.nix`,
  `postgresBackup.nix`, woody inline); raw rclone CLI use is now `nix shell
  nixpkgs#rclone`. If a Drive remote ever returns: its OAuth refreshes tokens
  into the config file → a read-only sops INI can't serve it, unlike the
  Filen-API/SFTP backends in use (`sources/rclone.md`). Born as commit
  `d8bd1ed "adding cloud drives"`; the graph below predates deletion and is
  still accurate for every consumer module.
- Actual remote graph (unit names from `fileSystems` paths, all `fsType = "rclone"`):

| host | mount | remote | config source | module line |
|---|---|---|---|---|
| rex | `/mnt/filen/users/jeromeb.mount` | `filen:users/jerome` | sops `secrets/users/jeromeb/rclone.ini` | `users/jeromeb.nix:38-69` |
| woody | `mnt-nas-immich.mount` etc. | `immich:`/`paperless:`/`rsyslog:` SFTP → Synology | static `/etc/rclone-mnt.conf` (woody only) | `modules/immich.nix:69-95`, `paperless.nix:65+`, `loghost.nix:51+`, `woody/default.nix:585-606` |
| woody | `mnt-filen-services-postgres.mount` | `filen:services/postgres` | sops `secrets/services/postgres/rclone.ini` | `modules/common/postgresBackup.nix:34-61` |
| mrpotatohead, buzz | `mnt-filen-services-nextcloud.mount` (+ tmpfiles-resetup unit) | `filen:services/nextcloud` | sops `secrets/services/nextcloud/rclone.ini` | `modules/nextcloud.nix:238-291` |
| mrpotatohead, buzz | `mnt-filen-services-postgres.mount` | same filen remote | same postgres INI | via `modules/nextcloud.nix` importing `postgresBackup.nix` |

- All mounts: `vfs-cache-mode=full`, shared `cache_dir=/var/cache/rclone`, automount
  (`noauto`/`x-systemd.automount`), `nodev`, log-file to `/var/log/rclone/…` (keeps
  unit/journal logs sparse: rclone logs to file instead); the nextcloud one is the
  special boy with `_netdev`, `nofail`, and the tmpfiles-resetup dance
  (`nextcloud.nix:120-141,291`). Per-mount rclone INIs via sops get
  `restartUnits` wiring so credential rotation re-stages the mount config.
- rclone presence on PATH: every host with these mounts gets rclone from a module
  (woody `woody/default.nix:303`, nextcloud hosts `modules/nextcloud.nix:252-254`,
  rex previously `google-drive.nix:8` — deleted 2026-10-18) — the `mount.rclone`
  helper path is satisfied (`sources/rclone.md`).

## Common gotchas across the slice

- `peerix` is referenced as a commented-out import in `woody/default.nix:34` and
  `rex/default.nix:26` but `modules/peerix.nix` does not exist in the tree — dead comments
  (peerix was another binary-cache idea, superseded by harmonia here).
- The nebula/ygg interface-scoped firewall style (`networking.firewall.interfaces.*`) is
  fleet idiom; none of these five modules widen the public default-zone TCP set except
  radicle (8776, needs the internet) and reticulum (UDP + multicast, WAN-side discovery).
- Journald noise ranking for this slice: k3s `--debug` ≫ rclone log-file redirections
  (journal-sparse by design, logs go to /var/log/rclone) > radicle (Restart 30s) >
  reticulum (Restart 3s, shortest retry) > harmonia (Type=notify + socket activation).
