# Hardness & resilience — hardening module inventory vs alerting

`status: current (researched 2026-10-17)`

Feeds: `sources/journald-remote-and-rsyslog-forwarding.md`,
`concepts/observability-stack.md`, `concepts/nixos-rollout-automation.md` (the
other researcher owns upgradeHealth mechanics; this page only covers the
**alerting side** of it).

## `modules/hardening.nix` inventory

Vanilla-nixpkgs-hardening profile (joachifm/emily copy; header warns it trades
stability):

- `nix.settings.allowed-users = [ "@users" ]` (default); scudo allocator commented out.
- `security.lockKernelModules`, `security.protectKernelImage`,
  `security.forcePageTableIsolation`, `security.allowSimultaneousMultithreading = false`,
  `security.virtualisation.flushL1DataCache = "always"`.
- `security.apparmor.enable` + `apparmor.killUnconfinedConfinables`.
- Kernel params: `slab_nomerge`, `page_poison=1`, `page_alloc.shuffle=1`, `debugfs=off`;
  blacklist of ~20 obscure protocols/filesystems (ax25…ufs).
- sysctl: `kernel.kptr_restrict=2` (**mkOverride 500** — high priority override),
  `net.core.bpf_jit_enable=false`, `kernel.ftrace_enabled=false`,
  `log_martians=true`, **`rp_filter=2` (loose, mkDefault — deliberate: strict(1)
  drops asymmetric nebula/wg return traffic)**, ICMP redirect/broadcast
  hardening, `networking.firewall.enable = true`.
- Lynis scorekeeping: `security.loginDefs.settings.SHA_CRYPT_MIN_ROUNDS = 5000`
  (AUTH-9230); clamav commented out (HRDN-7230). `linuxPackages_hardened` kernel
  commented out.

## Who actually gets it (from imports — contradicts the prompt's premise)

| host | hardening.nix | evidence |
|---|---|---|
| **jessie** | ✅ live | `hosts/headless/jessie/default.nix:21` |
| **mrpotatohead** | ✅ live + **2 overrides** | `mrpotatohead/default.nix:17,75-99`: `forcePageTableIsolation=false` (PTI panic — EPYC guest reports no PTI),   `apparmor.killUnconfinedConfinables=false` (killing unconfined processes would take down the nginx/php-fpm path) |
| buzz | ❌ commented | `buzz/default.nix:26` |
| pricklepants | ❌ commented | `pricklepants/default.nix:18` (reads "retired"), has own nebula cap bounding instead |
| lenny/rex/slinky/sid/woody/zurg | ❌ none | not imported |

> CONTRADICTION: `mrpotatohead/default.nix:83-87` comment says hardening "asks for
> strict rp_filter (1) … Set both to 1 to go strict", but `modules/hardening.nix:108-110`
> now defaults `rp_filter` to **2 (loose)** with an explanatory comment about VPN
> gateways — the host comment reflects an older module state; current effective
> value is 2 on both layers (the explicit host sysctl `= 2` is then redundant but
> harmless).

Related but separate: `modules/common/mem.nix` (`commonMem.enable`, earlyoom
with prefer/avoid process regexes, memory-pressure sysctls force-equal to
zram.nix's, per-service MemoryHigh/MemoryMax caps) and `modules/common/zram.nix`
(`zramSwap` lz4 @75%, swappiness 180 …) — these cover the "no single service
starves / OOM kills cleanly" side. Ties to monitoring in the sense that the
sanctioned OOM path (earlyoom prefer-list: vaultwarden/minetest/java) and the
per-service `MemoryMax` are the knobs a CPU/RAM alert would trip through — but
**no metric thresholds from node_exporter drive them**; earlyoom is the only
automatic responder.

## Alerting story (what fires, and where from)

- **Not Prometheus/Alertmanager**: zero `alertmanagers`/`rules` config, zero
  alertmanager services anywhere. The single alerting channel is
  `systemd.services."notify-telegram@"` (`modules/common/update.nix:138`),
  a template unit that curls Telegram (`sops` secrets `telegram/group_id`,
  `telegram/bot_token`) with host, unit, exit code, `systemctl status` tail and
  journal tail.
- Failures wired into it:
  `nixos-upgrade.onFailure` (update.nix),
  `borgbackup-job-{minetest,minecraft-bedrock,pricklepants}.onFailure`
  (their modules), and
  `upgradeHealth.enable` hosts: `upgradeHealth.nix` runs `systemctl --failed`
  after settle delay, **excludes its own unit / notify-telegram@ / nixos-upgrade
  / rebuild units**, fires `notify-telegram@<failed-unit>` **before** rolling
  back and rebooting (so the alert is sent synchronously — a queued one would be
  lost during shutdown), writes the failed-set guard file
  `/var/lib/nixos-upgrade-health/rolled-back-from`, then
  `nixos-rebuild --rollback switch` (corrected 2026-10-18 from the
  ng-incompatible positional `rollback`; see the resolved CONTRADICTION in
  c. nixos-generations-activation) + reboot. Plan doc `docs/superpowers/plans/2026-10-03-upgrade-health-auto-rollback.md:113`
  records *why failed notify units are excluded*: failed units survive a
  `switch` and persist **across reboots into the next generation**; a host
  without telegram sops secrets would fail notify units permanently and would
  otherwise roll back every hour forever.
- On mrpotatohead only (`upgradeHealth.enable = true`, HOSTS.md). Enabled hosts
  evidently suffice for it: the check is `systemctl --failed`-based, not
  prometheus-based — it survives even with monitoring down (journal is the
  source of truth, and per `modules/logging.nix` the volatile journal is
  mirrored to woody's syslog copy, so post-mortems survive a wiped client boot).
- Zabbix (live on woody: zabbix74 web on nginx :80 + agent on localhost) is the
  one remaining *proactive* monitor; nothing else in the fleet sends Zabbix
  agent traffic (rex has only the zabbix.agent **package** installed, its
  agent service commented out), so the Zabbix server sees woody only.
- Gap inventory: no   alertmanager / no alert rules / no dashboard-as-code /
  remote hosts' node metrics uncollected (only woody + fritz are scraped) /
  grafana secret_key still the public example / ~~borg repos grow
  unbounded~~ — fixed 2026-10-18: weekly `borg-prune` + per-repo
  `quota = "50G"` (`modules/borg-server.nix`, ADR-0012).
