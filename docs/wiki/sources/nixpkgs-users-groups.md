# nixpkgs users-groups (users.users semantics) + PAM limits + networking.domain

Status: current (researched 2026-10-17)

Source: `nixpkgs-unstable` @ repo flake.lock rev `ac6b2166…`
(`nixos/modules/config/users-groups.nix`, `nixos/modules/security/pam.nix`,
`nixos/modules/tasks/network-interfaces.nix` from the local eval copy) +
home-manager `nixos/common.nix` (nix-community/home-manager master). Basis for
the fleet's `users/donquezz.nix` + `users/jeromeb.nix` (see
concepts/host-baseline.md).

## `users.users.<name>` semantics

- `isNormalUser = true` sets defaults: `group = "users"`,
  `createHome = true`, `home = /home/<name>` (`homeMode 700`),
  `useDefaultShell = true` (→ `users.defaultUserShell`), `isSystemUser = false`
  (users-groups.nix 480–487). Exactly one of `isNormalUser`/`isSystemUser` must
  be true.
- Working hashes go in `hashedPassword`; if
  `users.mutableUsers` = true (default), passwords are set only at first
  creation — existing users keep the password a human last passwd. With
  `mutableUsers = false` the declarative hash wins every activation
  (immutable-users idiom). Hashed-password precedence is also different with
  `systemd.sysusers`/`userborn` enabled.
- UIDs are checked unique at eval (`uidsAreUnique`); fixed uids like the
  fleet's `uid = 1003` are legal & idempotent (deactivates the
  auto-assignment drift, "machine account"-style declarative identity).
- Sub-UID ranges: `autoSubUidGidRange` auto-approved default true for
  isNormalUser w/o explicit subUid/subGidRanges.
- Wheel sudo: `security.sudo.wheelNeedsPassword` default true (sudo.nix) —
  `wheel` membership + hashedPassword (mutableUsers) is what makes the
  donquezz-style account a password-sudoable admin.

## authorized keys (per-user)

Lives in `services/networking/ssh/sshd.nix:96–163` but rendered per user via
`users.users.<name>.openssh.authorizedKeys.keys` / `.keyFiles`
(declared in `nixos/networking/ssh/sshd.nix` — digest:
`sources/nixpkgs-ssh-module.md`): declarative
`authorized_keys.d/<user>` files, mode 0444 — no mutable
`~/.ssh/authorized_keys` needed.

## home-manager NixOS-module defaults (user overlays)

- `home-manager.useUserPackages` / `useGlobalPkgs`: **both mkEnableOption ⇒
  default false** (home-manager `nixos/common.nix`). With `useUserPackages`
  HM installs user packages via `users.users.<name>.packages`; with
  `useGlobalPkgs` HM skips its own `nixpkgs.*` options and uses system pkgs.
- `backupFileExtension` (fleet sets `"hmbackup"` in users/jeromeb.nix) is an
  option on this module; `extraSpecialArgs` feeds `inputs` into the HM module
  args (same pattern in the fleet).
- The NixOS-side plumbing wires `home = users.users.<name>.home`,
  `username`, `uid`, and caches nothing unless `enableLegacyProfileManagement`
  (default false) — modern HM-on-NixOS doesn't create per-user nix profiles.

## login shells

- `useDefaultShell` ⇒ `users.defaultUserShell` (fleet: jerk user
  `shell = pkgs.zsh` + `programs.zsh.enable = true`). isNormalUser default
  shell is the system default (bashInteractive) unless overridden.
- Deprecated: `pkgs.zsh` as literal shell is fine; the "command-not-found" and
  other profile hooks come from `environment.sessionVariables` +
  `programs.<shell>.enable` modules, not from the user record.

## PAM login limits

- `security.pam.loginLimits` (pam.nix:1939+): list of
  domain/type/item/value records rendered into `/etc/security/limits.conf`
  semantics (limits.conf(5)); applies to **PAM** sessions only —
  "these limits do not apply to systemd services, whose limits can be changed
  via systemd.settings.Manager" — that upstream carve-out (limits vs
  DefaultLimitNOFILE) is exactly the split the fleet uses
  (ulimit.nix for shells, `systemd.settings.Manager.DefaultLimitNOFILE` for
  services in modules/common/update.nix).

## `networking.domain` semantics (domain.nix upstream)

- `networking.domain` default null: "The system domain name. **Used to populate
  the fqdn value**" (network-interfaces.nix:723). `networking.fqdn` default =
  `hostName + "." + domain` and throws if hostName empty or domain null.
- `networking.fqdnOrHostName`: readOnly convenience = FQDN if domain or fqdn
  set, else bare hostName — the option modules consume.
- Explicit upstream warning: domain is **not** a DNS-resolution knob; search
  domains live in `networking.search` / resolved/networkd.
  The fleet's `modules/common/domain.nix` therefore only contributes
  identity (`<host>.hosts.kauderwels.ch` for fqdn consumers), zero resolver
  behavior.
