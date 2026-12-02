# peerpatrol — fleet silent-death detection agent

Status: current (2026-10-18).

Peer-fleet absence monitoring, packaged from our own Zig tool
(github:j340m3/peerpatrol, flake input `peerpatrol` at flake.nix). It is the
operational code of the G1 option ranked first in
`syntheses/neglect-detection-options.md`: every host independently pings the
others, and one DOWN/UP transition per break goes to the shared
`notify-telegram` chat. No hub, no polling target, no new secrets.

## How the fleet runs it

- Invocation chain: `flake.nix` input `peerpatrol` (`inputs.nixpkgs.follows =
  "nixpkgs"` — peerpatrol builds its Zig package against the *fleet*
  nixpkgs, it owns no second nixpkgs) →
  `inputs.peerpatrol.nixosModules.default` imported by
  `modules/common/peerpatrol.nix` → enabled fleet-wide via
  `modules/common/default.nix`, so all 12 `nixosConfigurations` (bootstraps
  included) get the unit.
- Config generation `modules/common/peerpatrol.nix`: `members` =
  `builtins.attrNames` of `hosts/graphical` + `hosts/headless` (adding a
  host dir enrolls it; the agent requires its own hostname in `members` —
  `gethostname` must match a dir name, which matters for the bootstrap
  `mkDefault` hostnames); `checks` = one `{type="ping"; target=h.ip}`
  per `constants.host` entry that has an `ip` (`h ? ip` filter — lenny/rex
  lack the attribute outright, `h.ip != null` would crash eval; the
  `flake.nix` `peerpatrolCheck` assert pins the filtered count at 5).
- JSON written with `pkgs.writers.writeJSON`; `telegram.bot_token` /
  `chat_id` carry placeholders — real values arrive from files, not JSON:
  `tokenFile`/`chatIdFile` point at the existing sops aliases
  `sops.secrets."telegram/bot_token"` / `"telegram/group_id"` (belonging to
  `secrets/shared.yaml`; no new secret keys were added).
- The upstream module (`peerpatrol/flake.nix` `nixosModules.default`) maps
  `tokenFile`/`chatIdFile` to systemd `LoadCredential=` entries
  (`peerpatrol-token-file:`, `peerpatrol-chat-id-file:`) and passes
  `--token-file %d/…` / `--chat-id-file %d/…` in `ExecStart`. This is what
  makes DynamicUser + sops work: the unit runs as an anonymous user and
  cannot read `/run/secrets/*` (0400 root) directly, but systemd copies
  credentials into `%d/` (readable by the unit) at start.

## Agent behavior (what to expect on a phone)

- Zig 0.16 agent, musl static, ReleaseSafe; unit name `peerpatrol`
  (DynamicUser, `AmbientCapabilities=cap_net_raw` for ICMP, `StateDirectory
  =peerpatrol`, `Restart=on-failure` 5s, after `network-online.target`).
- Deterministic election (`src/election.zig`): a hash picks one owning
  host per check per scheduling bucket; an offline owner means that
  bucket is silently skipped, not failed.
- Transition-only alerts (`src/alarm.zig`): one DOWN message on first
  probe failure, one UP on recovery — no repetition while a host stays
  down. Accepted trade-off: a sleeping/suspended desktop (sid, slinky,
  zurg, rex, lenny) drops no probes, so "DOWN on lenny" in chat is
  bedside-alarm noise, meaningful only while a host is up.
- State file `monitor-state.txt` in `StateDirectory` is authoritative for
  recovery; deletes force a re-UP.
- Config errors exit 1 before any probing: missing bot token, empty
  members, hostname not in members, unknown check type, non-integer chat
  id, malformed tcp target.

## Where the seams are

- Override seam `config.load(..., SecretFiles)`: file contents (trimmed,
  max 4 KB) replace JSON token/chat-id before validation, so the same
  binary runs from a dev `config.json` or from LoadCredential copies.
  Flag parser in `src/main.zig` (`--token-file`, `--chat-id-file`,
  unknown-flag = usage error).
- The upstream module does not default `package` and does not bind
  `self` (proved unharmful for external imports: module arg `self` is
  foreign to another flake's `nixosSystem`); importing flakes set
  `package = inputs.peerpatrol.packages.x86_64-linux.default` — in
  ADR-0011's flavor (`docs/adr/`), `members` are the `hosts/graphical` +
  `hosts/headless` dir names. Its `agent-vm-check`
  nixosConfiguration boots the tool inside a VM and prints VMCHECK lines
  on ttyS0, package named explicitly.
- Tests: `zig build test` (config/election/alarm/probe smoke incl.
  SecretFiles override paths), nixos-side `checks.peerpatrol` asserts
  unit presence + both LoadCredential contents + ping-check count.
- Arch gate: upstream builds only `x86_64-linux` (musl target pinned in
  its flake), so `modules/common/peerpatrol.nix` wraps the service in
  `lib.mkIf pkgs.stdenv.hostPlatform.isx86_64` — slinky (aarch64) gets
  the module but no unit until upstream grows an aarch64 package.

> CONTRADICTION: none currently. Relation to
> `concepts/decentralized-monitoring.md`: this page operationalizes the
> ping-timer + notify-telegram family listed there; beze/zabbix absence
> lore still applies to the hub-style alternatives we rejected.
