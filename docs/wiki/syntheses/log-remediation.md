# Fleet log-remediation sweep — 2026-11-03

Evidence source: woody `/persist/rsyslog/<host>/` (loghost cutover, pass 5).
All fixes pushed to origin/main the same day; nothing here needs an ADR
(see session grilling Q14). Status vocabulary: **fixed** (verified live),
**deployed** (fix on main, host not yet rebuilt/verified), **open** (needs
user/on-host follow-up).

## Issue ledger

| # | Symptom (observed) | Root cause | Fix | Status |
|---|---|---|---|---|
| 1 | pricklepants minetest-server crash-looped; 38k `ModError` lines in current log | stale 2026 VoxeLibre game copy discovered by luanti 5.17 | commit 1baad0d pins `LUANTI_GAME_PATH=...voxelibre-game-0.92.3`, preStart parks stale dir | **fixed** — live generation verified 2026-11-03, 0 ModError / 0 restarts since switch, only benign lag warnings |
| 2 | all three mesh borg jobs starved: minecraft-bedrock repo empty (created 2025-07-08, never an archive), minetest/pricklepants repos stale | endlessh tarpit owns woody `:22` since 2026-10-27 (ssh hardening aspect); clients dialed default port and hung | commit 23475e8: `-p ${constants.sshPort}` on all three `BORG_RSH` | **deployed** — verify after next nightly runs (02:30 / daily) |
| 3 | jessie `minecraft-bedrock` job EROFS on `/run/lock/netavark.lock`; pricklepants+minetest jobs abort nightly at non-interactive `unknown unencrypted repository` prompt | borgbackup module hardening (`ProtectSystem=strict`) keeps `/run` RO beyond its own dirs; ephemeral borg caches drop the repo security stamp | e60f0bf: `/run/lock` ReadWritePaths + `BORG_UNKNOWN_UNENCRYPTED_REPO_ACCESS_IS_OK`/`BORG_RELOCATED_REPO_ACCESS_IS_OK` on both jobs (mesh-local family backups) | **deployed** |
| 4 | woody NM wifi profile broke when the SSID pre-shared key left the plain `wifi.nix` roster symlink/dotenv layer | NetworkManager ensureProfiles needed an env-file indirection | 454c3ff: `nm-wifi-env` service writes `/run/nm-wifi.env`, `environmentFiles = [ /run/nm-wifi.env ]` | **fixed** — verified live: `UPC5171371:wlp0s20f3:activated` in today's generation |
| 5 | woody immich-ml unit retried HOME inside a RO sandbox path | machine-learning unit needs a writable HOME | 454c3ff: `HOME=/var/lib/immich-ml` via StateDirectory | **fixed** — verified live: unit active with the new HOME in today's generation |
| 6 | mrpotatohead audit.log flooded (54k `auid=4294967295`, tens/day by uid 996/989) | audit rules only had broad SERVICE_START/STOP without exclusions | c4ed4ac: never-rules narrowed for uid=996/989 | **deployed, verified inbound** — potato's hourly upgrades picked it up: `uid=996/989` lines 0 in today's audit.log; generic `auid=4294967295` service noise (~10k/day) remains by design |
| 7 | mrpotatohead unreachable: woody logged **20339** `Handshake timed out vpnAddrs=[10.0.0.6] udpAddrs=[]` (current log since 2026-11-01 00:04); same pattern in history back to ≥2025-07 | potato's lighthouse endpoints in `modules/global/_constants.nix` (`85.214.10.114`, `[2a01:239:4ac:7300::1]`):4242 do not answer; every host's staticHostMap inherits the stale pair | none yet — needs on-host inspection | **open** (user action 1). Paradox recorded: potato logs still stream into woody live (TCP 514 via something ss doesn't show e.g. journald-relay or flappy tunnel), but `ping 10.0.0.6` = 100% loss, ssh/nebula handshake dead ⇒ ssh-only audit-rule verification impossible |
| 8 | pricklepants vaultwarden hourly `GET /api/sync` → `Failed to decode refresh_token from <IP>: Token has expired` spam | a **roaming portable client** (Telekom IPs: 80.187.x LTE ↔ 92.209.155.230 DSL) polling hourly with an expired refresh token; server-side rbw on woody syncs 200 OK | none needed server-side | **open** (user action 2: re-login that device) |
| 9 | silent backups were invisible for months (repo #2 unchecked since 2025-07) | no staleness monitoring; only onFailure paged | 454c3ff: new `modules/services/log-watchdog.nix` aspect: daily staleness check over `/persist/rsyslog`, 48h threshold, telegram pager via sops secrets; monitors woody/jessie/mrpotatohead/pricklepants, `expectedOff` = lenny/rex/slinky/buzz | **deployed** (woody) |
| 10 | fleet coverage matrix frozen: lenny silent since 2025-08-26, rex since 2025-09-05, slinky since 2025-09-04, buzz‬ offline-but-odd (60/60 empty files while holding live TCP 514/42069 sessions to woody) | parked by decision (Q10/Q11): buzz/lenny/rex/slinky are `expectedOff`; sid/zurg coverage is a `TODO` comment in `modules/services/logging.nix` | watchdog makes re-appearances visible | **parked** |

## User actions (no sudo available this session)

1. **mrpotatohead on-host inspection** (unblocks #6 verification + #7):
   on potato paste the output of
   ```
   ip -brief addr show; ip route show
   sudo systemctl status nebula@mesh --no-pager -n 50
   sudo ss -tnup | grep -E '514|4242'
   ```
   Then update `host.mrpotatohead.endpoints` in `modules/global/_constants.nix`
   (potato is a lighthouse; every peer inherits the negative cache until this is right).
2. **Vaultwarden**: on the commuting laptop/phone that polls hourly (Telekom APN / DSL peak),
   sign out + back in → the `Failed to decode refresh_token` spam stops.
3. **Sudo cleanup on woody** (attended):
   ```bash
   # legacy dynafile dirs that pre-date host-name templates (pricklepants' old src IP, localhost spam)
   sudo rm -rf /persist/rsyslog/10.0.0.1 /persist/rsyslog/127.0.0.1
   # empty stub files of expected-off hosts (recreated on their next real message)
   sudo find /persist/rsyslog/{lenny,rex,slinky,buzz} -name '*.log' -size 0 -delete
   ```

## Verification plan

- **Tonight**: jessie `minecraft-bedrock` job 02:30 → `ls -la woody:/var/lib/borgbackup/minecraft-bedrock/`
  should leave the 2025-07-08 mtime; minetest/pricklepants jobs at daily → repo dirs
  should get fresh `hints.*`/`index.*` + archives. Telegram stays silent on success.
- **Potato**: once SSHable again (`ssh -p 42069 donquezz@10.0.0.6`), confirm
  `readlink /run/current-system` contains the audit never-rules generation and
  `audit.log` day-counts drop from ~10k.
- **Wifi + immich-ml on woody**: verified live 2026-11-03 (wifi profile
  activated via the dotenv env service, ML unit active with the new writable HOME).
- **Watchdog**: next daily run sends a Telegram heartbeat/failure message listing any
  of the 4 monitored hosts >48h silent — expected one listing mrpotatohead? (no:
  48h threshold vs its live log flow ⇒ watch for a *false* alert if #7's transport
  silently degrades further).

## Round 3 — 2026-11-04 (morning after)

- **#7 mrpotatohead nebula: RESOLVED by parallel work** — the fleet's
  nebula root CA rotation + re-key (9bab596/2440b0b, landed while this
  sweep was running) restored potato: ping 10.0.0.6 answers
  (22–40ms), ssh :42069 works, and woody logged **zero** potato
  handshake timeouts on 2026-11-04 (was 20k+/48h). Potato's endpoints
  in `_constants.nix` are still the old Ionos values but the mesh
  routes anyway; refresh opportunistically.
- **Watchdog timer was broken, fixed (da64655)**: `requires =
  "sops-nix.service"` made log-watchdog.timer fail every fire
  ("Failed to queue unit startup job", 2026-11-04 00:07). No host has
  a sops-nix.service: **sops secrets render at activation time**
  (sops-install-secrets runs inside switch-to-configuration /
  nixos-upgrade-start, per journal) — `After=` is a harmless vestige,
  `Requires=` is fatal. Replaced with `ConditionPathExists` on the
  token.
- **Push blocker: resolved** — rbw agent unlocked again; da64655
  pushed clean. Yesterday's three "failed" pushes had in fact reached
  origin (jessie ran the `-p 42069` fix the same night).
- **borg minecraft-bedrock: transport fixed, watch the payload** —
  night-2 run connected on 42069, initialized the empty repo
  (config/data created 02:31), streamed ~20min/774MB, exited **0**…
  yet `data/` ended empty (hints.10 = 10 rolled-back transactions).
  Suspected server-side commit rollback; next night's run tells (the
  list/init pre-flight now succeeds, so create goes straight at a
  populated repo). If `data/` is still empty on 2026-11-05, dig with
  root on woody (`borg list` as the borg user) — the client's exit-0
  makes it look healthy.
- **jessie podman locks**: third EROFS frontier `/run/libpod/alive.lck`
  (hooks stay tolerant, so the backup continues; containers are NOT
  stopped during backup). Candidate fix: add `/run/libpod` to the
  job's ReadWritePaths — parked until the payload question resolves.

## Round 4 — 2026-11-06 (backup audit + mesh edge)

| # | Symptom | Root cause | Fix | Status |
|---|---------|-----------|-----|--------|
| B1 | minecraft-bedrock "0 data segments" scare | `data/` dirs are 0700 borg — non-root find/du silently counts nothing | verify with root: `sudo -u borg env HOME=/tmp BORG_UNKNOWN_UNENCRYPTED_REPO_ACCESS_IS_OK=yes borg list /var/lib/borgbackup/minecraft-bedrock` | **resolved 2026-11-06** — 3 archives (Nov 4/5/6 02:30); tiny hints file was normal; Nov 5/6 ~130KB runs = good dedup |
| B2 | minetest: no backup since 2025-10-21 | woody<->pricklepants mesh edge dead -> ssh sessions die mid-run | mesh restart (M1) + module 4242 fix | blocked on M1 |
| B3 | pricklepants repo never initialized (empty dir since Oct 16) | nightly sessions die before module auto-init completes | self-heals once ssh survives | blocked on M1 |
| B4 | matrix repo silent since 2025-10-21 | external mtrx device stopped backing up | user decision | open |
| M1 | woody<->pricklepants handshake deadlock since Nov 3 13:39/14:01 (24k sent / 24k timeouts / 1 received; prick's tunnels to jessie fine) | both nebula instances restarted into stale learned-address/punchy state; prick's replies never reach woody | `sudo systemctl restart nebula@mesh` on woody AND pricklepants; plus nebula.nix now opens udp/4242 on all module hosts | **resolved 2026-11-06** (ping 0% loss, logs flowing) |
| W1 | watchdog first real catch | timer + ConditionPathExists fix worked; flagged pricklepants at 48h | none | resolved |
| R1 | rex ships logs again (k3s, Nov 5) but roster says expectedOff; virtualboxClientDragAndDrop restart counter 2717 | fleet changed under the sweep | roster decision + investigate the restart loop | open |

**Post-M1 verification:** `ping 10.0.0.1` from woody; pricklepants files reappear
in `/persist/rsyslog/pricklepants/`; tonight 00:00 minetest job should complete
its list->init->create; then run B1's `borg list` for minecraft-bedrock and, if
empty, wipe jessie's client cache (`rm -rf /root/.cache/borg`, needs root) to
force a full re-upload.

## Round 6 — 2026-11-06 (verdicts + reticulum question)

| # | Symptom | Root cause | Fix | Status |
|---|---------|-----------|-----|--------|


- **B1 closed by user**: `borg list` as the borg user shows three archives
  (`jessie-minecraft-bedrock-2026-11-04/05/06T02:30`) — the Nov 4 run committed
  fine; the tiny `hints.26` was a normal fresh hints file and the ~130KB
  follow-ups were healthy dedup. No server-side rollback ever happened.
- **Cleanup done** (user, sudo): legacy `10.0.0.1`/`127.0.0.1` rsyslog dirs and
  the empty lenny/rex/slinky/buzz stubs are gone.
- **No pruning anywhere**: none of the three fleet borg jobs configures prune;
  archives accumulate until the server's 50G quota refuses writes (loud failure
  by design). First archive ~774MB, dailies are KB-scale → years of headroom,
  acceptable.
- **Decision: keep logging on nebula, not reticulum.** RNS buys no security over
  the mesh (nebula already binds each peer's VPN IP to a signed cert — a peer
  cannot spoof another host's log source, and the tunnel is encrypted), has no
  syslog-equivalent shipper (hand-written Python shipper + collector = new
  trusted code), and is the wrong throughput class for ~130MB/day streams.
  "Different user" doesn't map either: the client forwarder must read
  root-owned journals regardless. Where RNS *is* the right tool: an
  **out-of-band alert channel** — the woody<->pricklepants edge died and only
  the loghost could see it, i.e. a mesh-blind spot; an LXMF ping/alert via the
  existing reticulum overlay (potato lxmd / pricklepants transport node) would
  cover "host unreachable AND mesh path suspect". Candidate follow-up for the
  watchdog, not a migration.

## Round 7 — 2026-11-17 (zurg local-journal sweep)

Evidence source: **zurg's local journal** (user request: "fix the errors in my logfiles" — zurg is the working machine). First sweep of a host's local journal rather than woody's rsyslog volume. Fixes in commit 19a10c9 (zurg configuration.nix + the fleet-wide SSH_AUTH_SOCK value; rebased from 78e986c during push).

| # | Symptom | Root cause | Fix | Status |
|---|---------|-----------|-----|--------|
| Z1 | `nixos-upgrade` failed hourly since ≥ 2026-11-11 (4× today: 11:51/13:02/13:46/14:49): `cannot write modified lock file of flake 'github:j340m3/nixos'` | zurg's inlined autoUpgrade block (former `_update.nix`) still had `--update-input nixpkgs --commit-lock-file`; the shared `modules/system/update.nix` aspect fixed exactly this for the other hosts (`--no-write-lock-file`), zurg never got it (zurg imports only agent-md/nebula/sops, not `update`) | flags aligned with update.nix | **deployed + verified** (manual `nixos-upgrade` run 15:50: `Finished NixOS Upgrade`, exit 0) |
| Z2 | udevd `Failed to resolve group 'plugdev'` on every udev event, ~640 lines/48h | `programs.flashprog` ships `50-flashprog.rules` referencing `plugdev`; woody declared the group (line 640), zurg never did | `users.groups.plugdev = { }` + jeromeb membership | **deployed** |
| Z3 | pam_env warnings in every gdm/systemd-user session: `Expandable variables must be wrapped in {} <$XDG_RUNTIME_DIR/rbw/ssh-agent-socket> - ignoring` — and the consequence: SSH_AUTH_SOCK was **never set** in those sessions | `/etc/pam/environment` (from `environment.sessionVariables`) held the unbraced `$XDG_RUNTIME_DIR` form, which pam_env rejects | braced `\${XDG_RUNTIME_DIR}/rbw/ssh-agent-socket` in zurg + woody configs and `home.sessionVariables` (jeromeb.nix). nixfmt gotcha: `''${...}''` indented-string escapes get flattened to interpolation by nixfmt — use `"\${...}"` | **deployed** |
| Z4 | systemd-logind flood: **1,065,281** `Failed to execute suspend operation: Permission denied` lines on 2026-11-12 (10:00–13:52, ~100/s), 240k on 2026-10-25 (06:51); +1.07M journal bloat | GNOME auto-suspend is ON (`sleep-inactive-*-type='suspend'`, 900s) while zurg deliberately masks sleep/suspend targets; logind cannot start the masked target and (with gsd-power re-calling) loops tightly | dconf profile defaults: `sleep-inactive-{ac,battery}-type = "nothing"` | **deployed** |
| Z5 | `Nov 12 09:32:35 Timed out waiting for device /dev/disk/by-label/root` (one boot took ~27 min) | one-off nvme/btrfs label wait; three boots that day (reboot storm of the day) | none — watch item | **open, one-off** |
| Z6 | systemd-coredump: `nix` SIGBUS 2026-10-25 06:51:42 (same minute as the Z4 flood) | one-off; nix 2.34.9 | none — watch item | **open, one-off** |
| Z7 | dbus-broker-launch "Ignoring duplicate name" (org.gnome.keyring, IBus, portal…, ~130 lines/7d) | duplicate dbus service files across keyring/portal packages — standard GNOME-on-NixOS noise | none | **benign** |

Benign/known: kernel SGX-disabled, Bluetooth hci0 -16, `--update-input`
deprecation warning, mdadm MAILADDR + gdm.rename eval warnings (pre-existing).

**Notes / follow-ups**
- Deploy: rebuild zurg (switch picks up all four fixes; the dconf power
  change applies at next gdm login).
- Post-deploy verification (2026-11-17, switch to
  pvq6nhlpqc61csfdh5x911iykg22igzl): plugdev resolves with jeromeb as
  member, `/etc/pam/environment` carries the braced SSH_AUTH_SOCK, gsettings
  shows `'nothing'`, zero plugdev errors after `udevadm trigger`, no failed
  units. The 15:48 hourly fire that still failed raced the switch from the
  old unit — harmless, state cleared. A manual `nixos-upgrade` run at 15:50
  succeeded end-to-end.

## Round 7 addendum — loose ends closed (2026-11-17, same-day follow-up)

The three parked items were revisited; their parking reasons turned out
stale or trivially resolvable:

- **update aspect**: `secrets/shared.yaml` — the sops aspect's
  `defaultSopsFile`, i.e. already zurg's sopsFile — carries
  `telegram/group_id`/`telegram/bot_token` and is encrypted to zurg's host
  key (fingerprint age1wudmk6…; confirmed in the sops-install-secrets log).
  The "needs telegram secrets first" note was wrong. zurg now imports the
  update aspect; the inlined autoUpgrade block is deleted (the last
  `_update.nix` remnant, completing the ADR 0014 absorption). Inline
  duplicates dropped from zurg's config: `nix.settings.experimental-features`,
  `nix.daemonCPUSchedPolicy`/`IOSchedClass` (aspect provides both). Side
  effect: zurg gains the main substituters/trusted keys, `nix.gc`, the
  space-guard, `notify-telegram@` on upgrade failure, channel cleanup,
  min-free/max-free, zram, anti-hungry slice. Its old `--print-build-logs`
  flag is gone — the aspect's flags are fleet standard.
- **log shipping**: woody's loghost aspect already accepts TCP/UDP 514 on
  `nebula.mesh` (host firewall + `mesh.openInbound`); the forwarder targets
  `constants.host.woody.ip` (10.0.0.3) and zurg is a mesh member
  (10.0.0.10). zurg now imports the logging aspect: journald goes RAM-only
  (volatile, 64M) and `/var/log/journal` is wiped at switch — fleet
  standard, explicitly user-approved; the multi-month local history is
  deliberately dropped, woody is the sole durable copy from then on.
  Remaining gap: only sid (WSL), not a mesh member.
- **legacy /etc/nixos** (standalone flake, Oct 13): files are jeromeb-owned,
  no sudo needed. `update.nix` flags neutralized to
  `["--print-build-logs" "--no-write-lock-file"]` with a deprecation
  comment (it still imports that file, so a manual rebuild there would
  otherwise resurrect Z1); `configuration.nix` SSH_AUTH_SOCK braced (Z3).
  The flake stays pinned to its `inputs.self.outPath` snapshot — dead end
  by design; rebuilds must come from `github:j340m3/nixos`.

Verified: nixfmt/statix clean; zurg toplevel evals; `nix eval` confirms
`system.autoUpgrade.flags`, `sops.secrets` contains the telegram pair,
`services.rsyslogd.enable = true`, `journald Storage = "volatile"`.

### Deployed + verified (2026-11-18)

Generation 157 (built 2026-11-17 16:26) is the loose-ends build; live checks
the next morning:

- **update aspect**: `nixos-upgrade.timer`, `nix-gc.timer`,
  `notify-telegram@.service` and the space-guard ExecStartPre all present;
  sops-nix activation `Result=success` (telegram secrets decrypted into
  `/run/secrets.d/`).
- **logging aspect**: nixpkgs' `services.rsyslogd` module names the daemon
  **`syslog.service`** (not `rsyslogd`) and passes its config as a store
  path — there is no `/etc/rsyslog.conf`. `syslog.service` is active with an
  established TCP connection 10.0.0.10 → 10.0.0.3:514; journald is genuinely
  RAM-only (`File path: /run/log/journal/...`, ~10M). Don't grep for
  "rsyslogd" when verifying this again.
- **gotcha**: the `R /var/log/journal` tmpfiles rule raced journald during
  the switch, so the stale 1.9G persistent journal survived that activation.
  It is deleted at the next boot (tmpfiles runs before journald) or manually
  with `sudo rm -rf /var/log/journal`.

### mdmonitor failure (found during the 11-18 verification)

`mdmonitor.service` failed at every boot: zurg's `boot.swraid.mdadmConf` only
had `HOMEHOST`, so mdadm exits with "No mail address or alert command - not
monitoring" and md0 (RAID1, two NVMe) went unmonitored — this was the source
of the long-standing mdadm MAILADDR eval warning. No MTA on the host, so the
alert target is the fleet telegram path: `PROGRAM` now points at a generated
`mdadm-alert` script that posts hostname + mdadm event to the telegram group
(same sops secrets as `notify-telegram@`). Deploys with the next rebuild.
Broader note: any other host whose mdadmConf lacks MAILADDR/PROGRAM has the
same failing unit.


## Round 8 — 2026-11-27 (fleet rsyslog re-sweep)

Evidence source: woody `/persist/rsyslog/<host>/` (live dynafiles, 2026-11-23
→ 11-27). Volume: woody 3.9G / 1198 files, zurg 940M, jessie 789M,
pricklepants 253M, mrpotatohead 187M, rex 130M, buzz 129M, lenny 11M,
slinky 2.8M. Four repo-fixable defects, four open items that need host or
operator access.

| # | Symptom (observed) | Root cause | Fix | Status |
|---|--------------------|-----------|-----|--------|
| P1 | woody `artifact-publisher.service` failed hourly (17× on 11-27, 11× on 11-26): `error: cannot write modified lock file of flake 'github:j340m3/nixos'` | the 11-03 Z1 fix only patched `nixos-upgrade`; the publisher still ran `nix flake metadata` (line 121) and `nix build` (line 131) against the remote `github:` flake without the flag | `--no-write-lock-file` on both calls | **deployed** (tree, rebuild pending) |
| P2 | jessie `borgbackup-job-minecraft-bedrock` nightly 02:30: `Error: acquiring runtime init lock: open /run/libpod/alive.lck: read-only file system`, then `preHook: podman stop failed; backing up as-is` / `postHook: podman start failed; containers need manual start` | Round 3 opened `/run/lock` for the hardened unit, but podman 5 keeps its runtime lock in `/run/libpod`; the pre/post hooks swallow the failure (`|| echo`) so the job "succeeds" while containers stay down | `/run/libpod` added to `ReadWritePaths` | **deployed** (tree, rebuild pending) |
| P3 | zurg: **2,172,917** `Failed to execute suspend operation: Permission denied` lines on 2026-11-25 alone (flood starts 08:46:40, messages.log 5.1M lines) | exact recurrence of Z4: the dconf profile only set `sleep-inactive-*-type = "nothing"` without `locks`, so a per-user dconf override re-enabled auto-suspend against the masked `suspend.target` | `locks` added for both power keys; the profile default is no longer overridable | **deployed** (tree); verification blocked — zurg powered off since 11-25 22:49 |
| P4 | `modules/services/remote-builder.nix` still authorized `root@pricklepants` on every builder | key left behind when the host went away; dead trust entry replicated fleet-wide | key removed | **deployed** (tree) |
| P5 | pricklepants (lighthouse, 10.0.0.1) offline since 2026-11-23 00:06 (5 days); 100% ping loss, ssh timeout | before it vanished: earlyoom thrashing — 1,266 `notify_spawn_subprocess: fork error: Resource temporarily unavailable`, 1,103 `low memory! at or below SIGTERM limits`, 278 SIGTERM to `.lxmd-wrapped`, 3× `lxmf.service` status=137, 5× borg job failed, 3× upgrade killed status=15 | operator-side (VPS console); incident note in `.scratch/fleet-log-remediation-2026-11/issues/01-pricklepants-offline.md` | **open** |
| P6 | mrpotatohead `nixos-upgrade` fails hourly (18× on 11-27): always the same trivial `check-sshd-config.drv`; both `-rns` builders log `interrupted by the user` in the same second, then `Nix daemon disconnected unexpectedly` | undiagnosed client-side abort; the drv builds locally in 17 ms and its output has been built on woody, so the sshd config is valid. Not a builder OOM (daemons stay up, other builds in the same run succeed) | filed with evidence; needs root on potato/jessie to trace. The RNS shim layer is being reworked by another agent — do not duplicate that work | **open** (needs-info) |
| P7 | mrpotatohead `postgresqlBackup-nextcloud` failed every night since it was introduced 11-22 (6/6 runs, 01:15): `line 14: /mnt/filen/.../nextcloud.in-progress.sql.gz: Datei oder Verzeichnis nicht gefunden`, then `pg_dump: ... broken pipe` | not ENOSPC and not the rclone cache. nixpkgs provisions `location` with a tmpfiles rule, which runs at boot **before** the `noauto` + automount rclone mount exists: the directory is created on the local disk, the mount then covers it, and the generated script (which never runs `mkdir`) cannot create the file on the mounted view — gzip dies, `pipefail` kills `pg_dump` with EPIPE. On 11-23 the automount mounted at 01:15:05 and the redirect still failed one second later. Unit was silent: `onFailure = []`. (`nextcloud-update-plugins` 05:00 is separate and lives in the external nextcloud module) | `preStart = mkdir -p <location>` as the unit user + `onFailure = notify-telegram@postgresqlBackup-<db>.service`; operator applied the mkdir live and a manual run at 17:18:23 **succeeded** (`Deactivated successfully`, 20.7 s, 10.5M written) — first dump ever at that location | **deployed** (tree); first timer run after potato's upgrade path (P6) is fixed |
| P8 | woody immich server: 3,155 `ConnectTimeoutError ... localhost:3003, timeout: 10000ms` and many `Machine learning request ... failed for all URLs` (OCR + facial recognition, still active 16:27) | capacity, not config: one gunicorn worker (`MACHINE_LEARNING_WORKERS=1`) recycled ~every 30 min, 3.7G peak on a 7.5G host already using 6.6G swap; OCR backlog saturates the accept queue so connect() times out. More workers would worsen swap | none now; noted as a hardware limit | **parked** |

Benign / known this round: jessie SSH scanner noise and radicle handshake
failures; woody immich `duplicate key value violates unique constraint
"UQ_assets_owner_checksum"`; thousands of `opening a connection to remote
store 'ssh-ng://<host>-rns' previously failed` per upgrade run (the price of
declaring the same peers as builders and substituters; harmless, but it hides
real failures); the 11-27 11:13 woody upgrade failure was a transient DNS
outage (`Could not resolve host: api.github.com`) — resolution is healthy now,
and the 11:26 telegram notify exit 6 was the same DNS failure, not a unit bug.

Notes / follow-ups:
- zurg is not in `log-watchdog`'s `expectedOff`, so it will page ~48h after
  2026-11-25 22:49 (≈11-27 22:49) — expected, the host is deliberately off.
- `nix eval ...services.postgresqlBackup` throws the removed-option error for
  `period`; no definition exists in this repo (likely the external nextcloud
  module). The toplevel eval is unaffected, so `just check` stays green.
- The `notify-telegram@artifact-publisher.service.service` sighting was a
  one-off manual invocation, not a `%i` expansion bug; periodic notifications
  arrive with the correct single suffix.
- Why P1 happened at all: ADR-0020 keeps `flake.lock` out of git, so a
  `github:j340m3/nixos` ref has **no lock file** and every evaluation resolves
  all inputs in memory and then wants to write the result (hence the error,
  and the ~55 MB fetch per publisher run). `--no-write-lock-file` makes that
  resolution read-only but does not pin it: two publisher runs can resolve
  different upstream revisions if a branch head moved. Making publication
  reproducible needs a lock-carrying ref, which means superseding ADR-0020 —
  do not change `.gitignore` for this.

Verified: `just check` green on all hosts (`slinky` skipped: aarch64);
nixfmt clean on the four touched files.

P7 addendum (2026-11-27 17:18): the root cause above was confirmed by reading
the generated unit script and nixpkgs' tmpfiles rule — the failure was ENOENT at
the redirect, never a full cache. Operator created the directory on the mounted
view and ran the unit manually; it succeeded for the first time. The repo fix
(`preStart` mkdir + `onFailure`) is in the tree, so the next timer run on a host
that can actually upgrade is covered, and a failure now pages.
