# peerpatrol Fleet Wiring Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Run the user's peerpatrol monitoring agent on every NixOS host of the nixos flake, alarmed to the existing shared Telegram chat, with secrets supplied by the already-declared sops aliases.

**Architecture:** Two-repo chain: (1) peerpatrol (Zig agent + its own flake) gains `--token-file`/`--chat-id-file` flags and gains nixos-module options for them, delivered via systemd `LoadCredential` (fixes DynamicUser × sops 0400 permissions); its module stops requiring a `self` module arg (proved unbound in external imports — see Context). (2) After peerpatrol is pushed, the nixos flake gains it as an input and one fleet-wide module generates the agent config JSON from the existing host roster.

**Tech Stack:** Zig 0.16 (std.Io API), Nix flakes/flake-parts, sops-nix, systemd LoadCredential.

**Spec:** Design agreed in conversation; decisions recap in Context below.

## Global Constraints

- Zig code matches the existing std.Io style (`std.Io.Dir.cwd().readFileAlloc`, `init.io`); no legacy `std.fs` API.
- Alerting stays transition-only (alarm.zig untouched); state semantics untouched.
- No new sops keys in the nixos repo: reuse `sops.secrets."telegram/bot_token"` and `"telegram/group_id"` already declared in `modules/common/update.nix`.
- Every nixos input keeps the `inputs.nixpkgs.follows = "nixpkgs"` convention (flake.nix:8-72).
- The agent runs on all 12 nixosConfigurations via `modules/common`; membership = all host dirs; ping checks only for roster entries with `ip != null` (5 hosts).
- peerpatrol flake URL: `github:j340m3/peerpatrol`; peerpatrol work happens in the sibling checkout `/home/jeromeb/code/github/peerpatrol` (branch main).
- nix formatting: `nixfmt` (repo `formatter`), 2-space indent.
- Commit messages: short imperative, no scope prefix observed in either repo (check `git log --oneline -5` first and match).

## Review Focus

- Whitespace/newlines in sops-decrypted files (trailing `\n` is the norm) → trimmed before use. Pinned by test in Task 1.
- Garbage chat id (empty file, non-integer text) → one clear error, agent exits with it, unit crash-loops visibly. Pinned by test in Task 1.
- Secret file missing at start (sops not yet activated, wrong path) → error name surfaced in stderr, `Restart=on-failure` retries. Pinned by smoke run in Task 2.
- DynamicUser unit cannot read root-0400 sops files → LoadCredential indirection; systemd (root) reads the file, unit gets its own readable copy. Pinned by eval assertion in Task 5.
- Source of truth of member names: per-host `networking.hostName` must equal its directory name, else that host crash-loops `MemberSelfMismatch`. Pinned by grep check in Task 5.

## Context (decisions recap)

- **`self` is NOT auto-bound in external nixosSystem imports** — proven empirically against peerpatrol's pinned nixpkgs rev `fe13242281a67641c0102cdb1087f0ebe586c7df` with a scratch eval: "argument `self` is not externally provided, so querying `_module.args`". Therefore peerpatrol's module must not take `self`; the importing flake sets `package` explicitly.
- nixos roster (`global/constants.nix` `host` attrset): pricklepants=10.0.0.1, buzz=10.0.0.5, woody=10.0.0.3, mrpotatohead=10.0.0.6, jessie=10.0.0.7, lenny/rex/ygg entries exist. Host dirs: hosts/graphical = slinky, sid, woody, zurg, lenny, rex; hosts/headless = pricklepants, mrpotatohead, jessie, buzz, bootstrap, bootstrap-impermanent.
- Existing facts: `config.load(gpa, text, hostname) !Loaded` validates everything internally and sorts members; `main` takes `argv[1]` as config path with no flag parsing; upstream module (`flake.nix:34-67`) has options enable/package(default=keyed to self)/configFile and a systemd unit with `DynamicUser`, `StateDirectory=peerpatrol`, `ExecStart "${package}/bin/peerpatrol ${configFile}"`.
- Noise accepted: sleeping hosts produce transition-only DOWN/UP pings; only 5 meshed hosts are ping targets; buckets whose elected owner is offline are silently skipped.
- Sequence: peerpatrol implemented and pushed FIRST; nixos flake input requires the pushed branch.

---

### Task 1: peerpatrol — secret-file overrides in `config.load`

**Files:**
- Modify: `/home/jeromeb/code/github/peerpatrol/src/config.zig`

**Interfaces:**
- Consumes: existing `pub fn load(gpa: std.mem.Allocator, text: []const u8, hostname: []const u8) !Loaded`.
- Produces: `pub const SecretFiles = struct { token_file: ?[]const u8 = null, chat_id_file: ?[]const u8 = null };` and `pub fn load(gpa: std.mem.Allocator, io: std.Io, text: []const u8, hostname: []const u8, secret_files: SecretFiles) !Loaded` — file contents override JSON values before validation. Also produces internal `fn readTrimmed(arena: std.mem.Allocator, io: std.Io, path: []const u8) ![]const u8` and testable-pure `fn applySecrets(arena: std.mem.Allocator, cnf: *Config, token_text: []const u8, chat_id_text: ?[]const u8) !void` (error `ChatIdNotInt`).

- [ ] **Step 1: Write the failing tests** (add to the existing test block in config.zig; pure — no temp files, no Io needed)

```zig
test "applySecrets trims and overrides telegram values before validation" {
    var parsed = try std.json.parseFromSlice(Config, testing.allocator, sample_cfg, .{});
    defer parsed.deinit();
    var arena_state = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    try applySecrets(arena, &parsed.value, "tok-from-file\n", " -1001234567890 \n");
    try testing.expectEqualStrings("tok-from-file", parsed.value.telegram.bot_token);
    try testing.expectEqual(@as(i64, -1001234567890), parsed.value.telegram.chat_id);
}

test "applySecrets rejects non-integer chat id" {
    var parsed = try std.json.parseFromSlice(Config, testing.allocator, sample_cfg, .{});
    defer parsed.deinit();
    var arena_state = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena_state.deinit();
    try testing.expectError(error.ChatIdNotInt, applySecrets(arena_state.allocator(), &parsed.value, "tok", "not-a-number"));
}
```

(Allocation pattern may need adjusting to compile — the assertions are the contract.)

- [ ] **Step 2: Run tests to verify they fail**

Run: `zig build test` (workdir: `/home/jeromeb/code/github/peerpatrol`)
Expected: FAIL — `applySecrets` not defined.

- [ ] **Step 3: Implement** in config.zig

- `readTrimmed`: `std.Io.Dir.cwd().readFileAlloc(io, path, arena, .limited(4096))` then `std.mem.trim(u8, bytes, " \n\r\t")` (arena allocation; freed with the parsed config at exit).
- `applySecrets`: set `cnf.telegram.bot_token = trim(token_text)`; if `chat_id_text` non-null, trim and `std.fmt.parseInt(i64, t, 10) catch return error.ChatIdNotInt`, assign `cnf.telegram.chat_id`.
- `load`: new signature with `io` first param after gpa and `secret_files: SecretFiles` last; after `parseFromSlice`/`errdefer`, BEFORE any validation: if `secret_files.token_file) |p|` → `cnf.telegram.bot_token = try readTrimmed(...)`; if `chat_id_file) |p|` → `applySecrets` path for chat id (or read trim + parse inline; keep the pure `applySecrets` as the single override point: read both texts first, then call it once). All allocations via `parsed.arena.allocator()`.
- Update the two existing `load` call sites in this file's tests to pass `std.testing.io` (or the testing Io handle this codebase uses — check how other modules test io) and `.{}`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `zig build test`
Expected: PASS (old tests and the two new ones).

- [ ] **Step 5: Commit**

```bash
git add src/config.zig && git commit -m "config: secret-file overrides for telegram token/chat id"
```

### Task 2: peerpatrol — argv flags `--token-file` / `--chat-id-file`

**Files:**
- Modify: `/home/jeromeb/code/github/peerpatrol/src/main.zig`

**Interfaces:**
- Consumes: `config.SecretFiles` + new `config.load` signature from Task 1.
- Produces: CLI contract: positional config path (default `config.json`), `--token-file <path>`, `--chat-id-file <path>` accepted anywhere; unknown positional or flag → usage error exit 1.

- [ ] **Step 1: Write the flag parser** (replacing `const path = ...` at main.zig:14-15): loop `argv[1..]` with manual index; match `std.mem.eql(u8, std.mem.sliceTo(argv[i], 0), "--token-file")` / `"--chat-id-file"` (consume the next arg, error-exit `usage: --token-file needs a path` if none) or take first unconsumed non-flag as `path`; unknown flag → same usage error. Build `var secret_files: config.SecretFiles = .{}` as you go. Keep the "cannot read config" catch for `path orelse "config.json"` unchanged.

- [ ] **Step 2: Pass it through** — the `config.load(...)` call at main.zig:25 becomes `config.load(gpa, io, text, hostname, secret_files)`. Error message on the catch unchanged (prints `@errorName`, which must be one of `EmptyBotToken`/`ChatIdNotInt`/file errors for secret issues).

- [ ] **Step 3: Build and smoke-test the binary**

Run:

```bash
zig build && mkdir -p /tmp/pp-smoke && cd /tmp/pp-smoke \
&& printf 'tok-from-file\n' > token.txt && printf ' -1001234567890 \n' > chat_id.txt \
&& cat > cfg.json <<EOF
{"telegram":{"bot_token":"PLACEHOLDER","chat_id":0},
 "members":["$(hostname)"],
 "checks":[{"type":"ping","target":"127.0.0.1","interval_secs":999999}]}
EOF
timeout 2 /home/jeromeb/code/github/peerpatrol/zig-out/bin/peerpatrol cfg.json --token-file token.txt --chat-id-file chat_id.txt; \
timeout 2 /home/jeromeb/code/github/peerpatrol/zig-out/bin/peerpatrol cfg.json --token-file /nonexistent --chat-id-file chat_id.txt; \
timeout 2 /home/jeromeb/code/github/peerpatrol/zig-out/bin/peerpatrol cfg.json --token-file token.txt --chat-id-file chat_id.txt --chat-id-file bogus.txt
```

Expected: (1) prints `peerpatrol up: self=… members=1 checks=1` then times out (2) fails fast — `bad config cfg.json: Anyhow/FileNotFound` — no crash loop possible, exit 1 (3) `…: ChatIdNotInt`.

- [ ] **Step 4: Re-run unit tests** — `zig build test` → PASS.

- [ ] **Step 5: Commit**

```bash
git add src/main.zig && git commit -m "main: --token-file/--chat-id-file flags overriding the JSON config"
```

### Task 3: peerpatrol — nixos module: drop `self`, add tokenFile/chatIdFile via LoadCredential

**Files:**
- Modify: `/home/jeromeb/code/github/peerpatrol/flake.nix` (module at lines 34-67, agent-vm-check at 71-102, comment recipe at 30-33)

**Interfaces:**
- Consumes: Task 2 CLI flags.
- Produces: module options `services.peerpatrol.tokenFile` and `services.peerpatrol.chatIdFile` (`nullOr path`, default the nixos repo wrapper relies on), package option with NO default (importing flakes set it), systemd unit issuing `LoadCredential` + `%d` flags. This module is what nixos Task 5 imports.

- [ ] **Step 1: Rewrite the module** — replace `nixosModules.default = { config, lib, pkgs, self, ... }:` (flake.nix:34) with:

```nix
    nixosModules.default = { config, lib, pkgs, ... }:
      let cfg = config.services.peerpatrol;
      in {
        options.services.peerpatrol = {
          enable = lib.mkEnableOption "decentralized-monitoring agent (peer checks, Telegram alarms)";
          package = lib.mkOption {
            type = lib.types.package;
            description = "The agent package; importing flakes set this explicitly (this flake is not visible in module args from outside).";
          };
          configFile = lib.mkOption {
            type = lib.types.path;
            description = "Shared JSON config, identical on every member host.";
          };
          tokenFile = lib.mkOption {
            type = lib.types.nullOr lib.types.path;
            default = null;
            description = "File containing the Telegram bot token (text); overrides the config JSON `telegram.bot_token`. Typical source: sops-nix secret.";
          };
          chatIdFile = lib.mkOption {
            type = lib.types.nullOr lib.types.path;
            default = null;
            description = "File containing the Telegram chat id (integer text); overrides the config JSON `telegram.chat_id`.";
          };
        };

        config = lib.mkIf cfg.enable {
          systemd.services.peerpatrol = {
            wantedBy = [ "multi-user.target" ];
            wants = [ "network-online.target" ];
            after = [ "network-online.target" ];
            serviceConfig = {
              ExecStart = lib.concatStringsSep " " (
                [ "${cfg.package}/bin/peerpatrol" "${cfg.configFile}" ]
                ++ lib.optional (cfg.tokenFile != null) "--token-file %d/peerpatrol-token-file"
                ++ lib.optional (cfg.chatIdFile != null) "--chat-id-file %d/peerpatrol-chat-id-file"
              );
              LoadCredential = lib.optional (cfg.tokenFile != null) "peerpatrol-token-file:${cfg.tokenFile}"
                ++ lib.optional (cfg.chatIdFile != null) "peerpatrol-chat-id-file:${cfg.chatIdFile}";
              Restart = "on-failure";
              RestartSec = 5;
              # unprivileged run; ambient cap so shelled-out `ping` can open raw sockets
              DynamicUser = true;
              AmbientCapabilities = "cap_net_raw";
              # writable cwd for the agent's default state_path (`monitor-state.txt`);
              # systemd makes the state dir the working directory when WorkingDirectory is unset
              StateDirectory = "peerpatrol";
            };
          };
        };
      };
```

- [ ] **Step 2: Fix the two self-references** in agent-vm-check (flake.nix:71-102): delete `specialArgs.self = self;`, and add `package = self.packages.x86_64-linux.default;` to its `services.peerpatrol` attrset. Update the comment recipe (lines 30-33) to: importing flakes set `package` explicitly and may set `tokenFile`/`chatIdFile`; drop the now-wrong `specialArgs { monitoring = self; }` phrasing. Add one comment line to `systemd/peerpatrol.service` pointing systemd loaders at `LoadCredential=` + the two flags when using root-readable secret files.

- [ ] **Step 3: Verify the flake still works in-repo**

Run (workdir `/home/jeromeb/code/github/peerpatrol`):

```bash
nix build .#packages.x86_64-linux.default && nix build .#nixosConfigurations.agent-vm-check.config.system.build.vm
```

Expected: both succeed. (External-import correctness is already proven by the Context scratch eval; full external proof happens in nixos Task 5.)

- [ ] **Step 4: Commit**

```bash
git add flake.nix systemd/peerpatrol.service && git commit -m "nixos: external-importable module, token/chat-id secrets via LoadCredential"
```

### Task 4: gate — peerpatrol goes live on GitHub

**Files:** none (git + user action).

- [ ] **Step 1: Verify peerpatrol repo is clean and tests green** — `zig build test` PASS, `git status` clean, `git log --oneline -3` shows the three commits.
- [ ] **Step 2: STOP and ask the user** to push `main` (or to authorize pushing). Tasks 5-7 depend on the pushed revision (`github:` input). Do not proceed until the user confirms pushed.

### Task 5: nixos — flake input, fleet-wide wrapper module, eval check

**Files:**
- Modify: `/home/jeromeb/code/github/nixos/flake.nix` (inputs block after line 66; checks block lines 217-248)
- Create: `/home/jeromeb/code/github/nixos/modules/common/peerpatrol.nix`
- Modify: `/home/jeromeb/code/github/nixos/modules/common/default.nix` (append `./peerpatrol.nix` to the `imports` list)

**Interfaces:**
- Consumes: peerpatrol flake outputs pushed in Task 4 (`nixosModules.default`, `packages.x86_64-linux.default`, options `tokenFile`/`chatIdFile`).
- Produces: `modules/common/peerpatrol.nix` (fleet-wide wrapper, no interfaces exported); config JSON attrset `{ telegram = { bot_token = "sops-override"; chat_id = 0; }; members = [ <all 12 host dir names> ]; checks = [ 5 x ping ]; }`.

- [ ] **Step 1: Add the flake input** after the `nixos-wsl` input block:

```nix
    peerpatrol = {
      url = "github:j340m3/peerpatrol";
      inputs.nixpkgs.follows = "nixpkgs";
    };
```

- [ ] **Step 2: Create `modules/common/peerpatrol.nix`**:

```nix
{
  config,
  constants,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  members =
    builtins.attrNames (builtins.readDir ../../hosts/graphical)
    ++ builtins.attrNames (builtins.readDir ../../hosts/headless);

  checks = lib.mapAttrsToList (
    _: h:
    {
      type = "ping";
      target = h.ip;
    }
  ) (lib.filterAttrs (_: h: h.ip != null) constants.host);
in
{
  imports = [ inputs.peerpatrol.nixosModules.default ];

  services.peerpatrol = {
    enable = true;
    package = inputs.peerpatrol.packages.x86_64-linux.default;
    configFile = pkgs.writers.writeJSON "peerpatrol-config.json" {
      telegram.bot_token = "sops-override";
      telegram.chat_id = 0;
      inherit members;
      inherit checks;
    };
    tokenFile = config.sops.secrets."telegram/bot_token".path;
    chatIdFile = config.sops.secrets."telegram/group_id".path;
  };
}
```

- [ ] **Step 3: Wire it fleet-wide** — append `./peerpatrol.nix` to the `imports` list in `modules/common/default.nix` (after `./ulimit.nix`, before the users entry).

- [ ] **Step 4: Add an eval-only guard** mirroring the `upgrade-health` pattern (flake.nix:228-242, 246). Inside the same `let` block define

```nix
                peerpatrolEnabled = self.nixosConfigurations.mrpotatohead.config;
```

then

```nix
                peerpatrolCheck =
                  assert peerpatrolEnabled.services.peerpatrol.enable;
                  assert peerpatrolEnabled.systemd.services ? peerpatrol;
                  assert lib.hasInfix
                    "peerpatrol-token-file:${peerpatrolEnabled.sops.secrets."telegram/bot_token".path}"
                    (lib.concatStringsSep "\n" peerpatrolEnabled.systemd.services.peerpatrol.serviceConfig.LoadCredential);
                  assert lib.hasInfix
                    "peerpatrol-chat-id-file:${peerpatrolEnabled.sops.secrets."telegram/group_id".path}"
                    (lib.concatStringsSep "\n" peerpatrolEnabled.systemd.services.peerpatrol.serviceConfig.LoadCredential);
                  assert 5 == lib.length (lib.filter (h: h.ip != null) constants.host);
                  pkgs.runCommand "peerpatrol-check" { } "touch $out";
```

- note: the tokens `peerpatrol-token-file` / `peerpatrol-chat-id-file` are the LoadCredential names asserted above; (d) pins "ping check per roster host with ip" indirectly via the roster the wrapper consumes (constants already in scope at flake top level).
Then add `peerpatrol = peerpatrolCheck;` to the checks attrset (alongside `upgrade-health` in flake.nix:246).

- [ ] **Step 5: Lock the input and verify member names**

```bash
nix flake lock
nix flake metadata | grep -A3 peerpatrol   # locked rev == peerpatrol main HEAD after push
grep -r "networking.hostName" hosts/ | sort  # every host's hostName equals its dir name
```

Expected: lock updated, names match (Review Focus line #5; if a bootstrap host sets a different hostName, fix its hostName or its membership here before proceeding).

- [ ] **Step 6: Eval-verify one host fast**

Run: `nix build .#checks.x86_64-linux.mrpotatohead`
Expected: succeeds (this evaluates the full config incl. the new module, peerpatrol package, sops paths, LoadCredential).

- [ ] **Step 7: Format, commit**

`nix fmt` (only this task's files should change), then:

```bash
git add flake.nix flake.lock modules/common/peerpatrol.nix modules/common/default.nix && git commit -m "fleet: peerpatrol monitoring agent wired from constants roster"
```

### Task 6: nixos — full checks + vault documentation

**Files:**
- Create: `/home/jeromeb/code/github/nixos/docs/wiki/concepts/peerpatrol.md`
- Modify: `/home/jeromeb/code/github/nixos/docs/wiki/index.md`, `/home/jeromeb/code/github/nixos/docs/wiki/log.md`

**Interfaces:**
- Consumes: Tasks 1-5 as context. Produces: vault page (no code interfaces).

- [ ] **Step 1: Run the repo's lint gate** — `nix build .#checks.x86_64-linux.pre-commit` → success (deadnix/statix/shellcheck pass over the new files).
- [ ] **Step 2: Re-run the touched host eval** — `nix build .#checks.x86_64-linux.mrpotatohead` (fast; catches anything pre-commit reformatting broke). Also spot-check a breadth set: `nix build .#checks.x86_64-linux.{bootstrap,buzz,pricklepants}`.
- [ ] **Step 3: Write the vault page** `docs/wiki/concepts/peerpatrol.md`: what it does (hash-scheduled peer checks, one elected owner per bucket, transition-only DOWN/UP to the shared Telegram chat), how it's wired here (flake input, common module, config JSON derived from the host roster, 5 ping checks), secrets path (`telegram/bot_token`, `telegram/group_id` → `--token-file`/`--chat-id-file` via LoadCredential), and operational caveats: sleeping hosts = skipped buckets (silent, no alarms) + noise caveat accepted in design; adding a host = adding its dir, membership follows automatically. Follow existing vault page style.
- [ ] **Step 4: Update index and log** — add the page to `docs/wiki/index.md` under its section; append a dated line to `docs/wiki/log.md` (match existing format).
- [ ] **Step 5: Commit**

```bash
git add docs/wiki/ && git commit -m "wiki: peerpatrol fleet monitoring concept page"
```
