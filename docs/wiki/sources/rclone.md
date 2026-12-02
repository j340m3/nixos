current (researched 2026-10-17)

# rclone: NixOS packaging, mount-helper mechanics, Filen backend

Sources: nixpkgs package/module tree at the repo lock (`ac6b2166e7a9375683b8e98f860f273222337b16`),
today's nixos-unstable options.json, rclone.org docs pages, home-manager tests.

## There is no `services.rclone` NixOS module — filesystems and HM only

- options.json (`nixos-unstable`): **zero** `services.rclone.*` options. Any page
  describing an upstream NixOS module with `remotes`/`mounts` describes something else
  (or a third party).
- What upstream does support:
  - **`fileSystems` with `fsType = "rclone"`**: works because the rclone package installs
    FUSE mount helpers as symlinks — `postInstall` does
    `ln -s $out/bin/rclone $out/bin/rclonefs; ln -s $out/bin/rclone $out/bin/mount.rclone`
    (`pkgs/by-name/rc/rclone/package.nix`; rclone 1.75.0 at the lock). `mount(8)`-style
    helper lookup then translates mount options like `vfs-cache-mode=full`,
    `config=…`, `allow_other`, `args2env` into `rclone mount …` flags, and `args2env`
    exports the remaining options as `RCLONE_*` process env.
  - The helper must be **on the default PATH**, i.e. in `environment.systemPackages`
    (no `system.fsPackages` anywhere in this repo — the helper arrives through plain rclone
    installs); athe explicit `cache_dir` mount option matters: systemd runs mount helpers
    with an empty environment, so without one the VFS cache has no writable home.
  - **home-manager `programs.rclone`** (not used here) does offer `remotes.<name>` with
    typed `config` and per-mount systemd user services (`rclone-mount:<name>@<remote>`,
    Type=notify) — that's the place where "declarative remotes" actually exist today, per
    HM test `tests/modules/programs/rclone/mount-service-generation.nix`.

## Filen backend: rclone native since 1.73

- rclone.org/filen/ — remote type **`filen`**, **Tier 1**, auth = account email +
  password + an **API key obtained via the Filen CLI** (`filen-cli` → `export-api-key`);
  changing the account password invalidates the config (docs' warning).
- Fleet runs rclone 1.75.0 (coincides with the lock), so all `filen:`-prefixed remotes in
  this repo's sops INIs can use the native backend (`type = filen`) — the alternative
  historically was Filen's WebDAV endpoint. The INI contents are encrypted
  (`secrets/users/jeromeb/rclone.ini`, `secrets/services/postgres/rclone.ini`,
  `secrets/services/nextcloud/rclone.ini`) so which flavor is live can only be confirmed
  on a host; the fleet does not otherwise touch rclone config (`rclone config` never run
  in repo code paths).

## Token-refresh mechanics: where Dev/storage mounts differ

- **SFTP + Filen remotes carry no OAuth tokens** — nothing ever needs write-back to the
  config file, so pointing mounts straight at read-only sops plaintext INIs
  (`config=/run/secrets/…`) is safe. (All mounts in this repo do exactly that.)
- **Google Drive (`type = drive`) is the awkward one**: rclone refreshes OAuth tokens
  itself and **updates the config file** on disk; mounting from a read-only secret store
  (agenix/sops) makes refresh fail and `mount` units can't use systemd `LoadCredential`.
  Community NixOS modules solve this by staging a writable copy under `/run/rclone/…`
  (Avunu/nixos-rclone README documents the pattern). This repo has **no drive remote at
  all** (see concept page) — the pattern is worth remembering if Google Drive ever comes
  back.
- Headless auth for a new drive remote is one-time (`rclone authorize "drive"` elsewhere
  or an OAuth-refresh token in rclone's config) — no extra "channelToken"-style option
  exists.

## Fleet usage map

Curated by this research: three sops INI configs drive the *Filen* remote surface
(user / nextcloud / postgres) and a static `/etc/rclone-mnt.conf` on woody drives the
*Synology SFTP* mounts — full host→remote→mount-point table and journal/bor logs tradeoffs:
`concepts/fleet-misc-services.md`; the database/media backup story is
`concepts/backup-stack.md` (app-level: Filen + SFTP mounts are the *storage* for
postgres dumps and born-remote media, not additional jobs).
