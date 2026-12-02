# nixpkgs OpenSSH module (`services.openssh`)

Status: current (researched 2026-10-17)

Source: `nixpkgs-unstable` @ `ac6b2166e7a9375683b8e98f860f273222337b16` (flake.lock `nodes.nixpkgs`)
— `nixos/modules/services/networking/ssh/sshd.nix` (local eval copy
`/nix/store/psk67z2p5aigw7hb8866hwir1rkdn8vl-source/...`), plus
`nixos/modules/programs/ssh.nix` (knownHosts) and
`nixos/modules/services/security/endlessh.nix` (tarpit). This is the module the
fleet's `modules/common/ssh.nix` configures.

## `settings` freeform + legacy rename wall

- `services.openssh.settings` is a **freeform** attrsOf `sshd_config(5)` key/value
  (`settingsFormat = pkgs.formats.keyValue`; lineno 475–747). Typed sub-options
  exist for a known set (`PasswordAuthentication` default `true`,
  `KbdInteractiveAuthentication` default `true`, `PermitRootLogin` default
  `"prohibit-password"`, `AllowGroups`, `AllowUsers`, `Banner`, `ModuliFile`,
  `LogLevel`, `UseDns` default false, `X11Forwarding` default false,
  `AuthorizedPrincipalsFile` default `"none"`).
- Legacy flat options are `mkRenamedOptionModule`d into `settings.*`
  (`challengeResponseAuthentication` → `KbdInteractiveAuthentication`,
  `passwordAuthentication`, `useDns`, `permitRootLogin`, `logLevel`, `macs`,
  `ciphers`, `kexAlgorithms`, `gatewayPorts`, `forwardX11`, `moduliFile`;
  `banner` is `mkRemovedOptionModule` — "Use settings.Banner instead").
- `extraConfig` (lines verbatim) is concatenated **after** the generated
  settings file into the final `sshd.conf-final` (lines 82–89). `Port`,
  `ListenAddress`, `AuthorizedKeysFile`, `HostKey` lines are injected via
  `mkOrder 0` into `extraConfig` (lines 893–914).
- sshd_config validity is checked at build time: `system.checks` runs
  `sshd -G -T -C lport=<port> -f <conf>` for every port/listenAddress (916–935).

## Firewall / ports / sockets

- `openFirewall` default **true** → `networking.firewall.allowedTCPPorts +=
  cfg.ports` (line 874). Turning the firewall off elsewhere removes the hole.
- `ports` default `[22]`; `listenAddresses` overrides default all-addr listening
  and does **not** open firewall ports itself (330–369).
- `startWhenNeeded` default **false** (26.11) — plain daemon (`Restart =
  "always"`, `KillMode = "process"`, restartTriggers on sshd_config change).
  Socket-activated mode uses `TriggerLimitIntervalSec = 0` so brute force can't
  shut the socket down (806–820).

## Host keys

- Default `hostKeys`: rsa 4096 → `/etc/ssh/ssh_host_rsa_key` + ed25519 →
  `/etc/ssh/ssh_host_ed25519_key` (371–403). `sshd-keygen.service` generates a
  key only when missing (`ConditionFileNotEmpty |!path`, 986–1014). Keys at
  arbitrary paths (e.g. a sops secret path) are legal — `HostKey <path>` per
  entry.

## authorized keys

- `users.users.<name>.openssh.authorizedKeys.keys` (listOf singleLineStr) and
  `.keyFiles` (listOf path, read at build time) render to
  `/etc/ssh/authorized_keys.d/<user>` mode 0444 (96–163).
- Default `authorizedKeysFiles` = `%h/.ssh/authorized_keys` +
  `/etc/ssh/authorized_keys.d/%u` (885–887); `authorizedKeysInHomedir` default
  true disables the home-file part for fully declarative setups.

## knownHosts (client side, `programs.ssh.knownHosts`)

- Declared in `nixos/modules/programs/ssh.nix:159+`; alias
  `services.openssh.knownHosts` → `programs.ssh.knownHosts` (sshd.nix:184).
  Per entry: `hostNames` defaults to `[ <attrname> ] ++ extraHostNames`
  (explicit hostNames drops the default), `publicKey` (string) or
  `publicKeyFile` (read at build → store). Rendered into global
  `/etc/ssh/ssh_known_hosts`.

## Algorithms

- `enableRecommendedAlgorithms` default **true** (26.11): NixOS-curated
  KexAlgorithms (mlkem768x25519, sntrup761… ), Macs and Ciphers override
  upstream defaults (418–687).

## related modules

### endlessh tarpit (`services/security/endlessh.nix`)

- `port` default 2222 (`example = 22` — upstream warns port 22 "may conflict
  with services.openssh"); `openFirewall` default **false**; `DynamicUser` +
  `CAP_NET_BIND_SERVICE` when port < 1024, heavily sandboxed (PrivateTmp,
  MemoryDenyWriteExecute, SystemCallFilter…).
- Class of use: expose a fake SSH banner port to scanners while real sshd lives
  elsewhere.

### fail2ban (`services/security/fail2ban.nix`)

- `daemonSettings.Definition` defaults: `logtarget = "SYSLOG"`,
  `socket = /run/fail2ban/fail2ban.sock`, `pidfile = /run/fail2ban/fail2ban.pid`,
  `dbfile = /var/lib/fail2ban/fail2ban.sqlite3` (422–427). Default `DEFAULT`
  jail: `backend = "systemd"` (journal), `ignoreip = 127.0.0.1/8 [::1] +
  cfg.ignoreIP`, plus an auto sshd jail whose port defaults to
  `services.openssh.ports` (431–447).
