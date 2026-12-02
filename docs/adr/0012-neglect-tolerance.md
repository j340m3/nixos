# ADR-0012: Neglect tolerance — hosts survive six months unattended

**Date**: 2026-10-18
**Status**: accepted (guiding principle)
**Deciders**: j340m3

## Context

ADR-0000 (update independence) and ADR-0003 (hourly self-upgrade) already
make hosts update themselves. ADR-0007 makes them repair a broken
activation. But the full acceptance test is harsher: *put every server
away for half a year, come back, and everything should still be running.*
Two things broke under that test in 2026-10: the buzz VPS went offline
with nobody noticing (no absence detection exists), and append-only borg
repos grew without a ceiling. Human-paged failure alerting already works
fleet-wide over Telegram (`notify-telegram@`).

External monitoring services (healthchecks.io, hosted anything) are
rejected on principle. The knowledge vault documents the full research of
in-fleet/alternative approaches:
`docs/wiki/syntheses/neglect-detection-options.md`.

## Decision

A headless (24/7) host is neglect-tolerant when all four hold — these are
the acceptance criteria of this principle, each backed by an existing
mechanism or an explicit deferral:

1. **Self-update** — floating-lock hourly `system.autoUpgrade` with
   `allowReboot` (ADR-0003). No host may require another to update
   (ADR-0000).
2. **Self-repair** — `upgradeHealth.enable` after boot and after every
   successful upgrade (ADR-0007), on every always-on host. Woody is the
   graphical-class exception: it is server-only in practice (KDE reachable
   via xrdp, nobody at the display), so the saved-work concern behind
   ADR-0007's graphical exclusion does not apply. laptops stay excluded.
3. **Bounded growth** — every growth surface either self-prunes or turns
   exhaustion into a visible failure. Borg repos on woody have both a
   weekly `borg-prune`+`compact` service and a per-repo `quota`, so a
   broken prune surfaces as "backup failed" → Telegram, not as a full
   NAS.
4. **No silent triple store** — failure alerting is Telegram via
   `notify-telegram@`; absence (silent-death) detection is *explicitly
   deferred*: no external SaaS is added, and the researched in-fleet
   design (peer ping timers, `modules/fleet-monitor.nix`) is deployed
   only when actually wanted. Until then a dead host is noticed by a
   human, not by the fleet. This deferral is a deliberate, recorded gap —
   not satisfied neglect-tolerance, and tracked in the synthesis page.

Zabbix on woody remains a dormant proof-of-concept; it may be retired
separately.

## Alternatives Considered

### External dead-man's switch (healthchecks.io)
- **Pros**: the only option that survives even woody dying; one stale
  curl per host.
- **Cons**: fourth-party dependency for the paging path.
- **Why not**: the operator rejects external services for monitoring.

### In-fleet monitoring now (Gatus pair, prometheus + alertmanager cluster, netdata, …)
- **Pros**: dashboards, history, absence detection in one jump.
- **Cons**: new daemons on a 1-core/1.8GB host, per-tool alert config,
  watcher-of-the-watcher problem still needs solving; compared and
  ranked in `docs/wiki/syntheses/neglect-detection-options.md`.
- **Why not**: YAGNI — the fleet's actual question is still "did a host
  go dark?", which the deferred ~zero-RAM ping timers answer. Gatus-style
  metric absence rules remain a clean later upgrade (the endpoints map
  1:1 to future `up{instance}` rules).

### Silence the borg gap by doing nothing
- **Pros**: nothing to maintain.
- **Cons**: half a year of unpruned append-only archives fills the NAS
  quietly.
- **Why not**: prune already exists; quota is one option per repo and
  converts the failure mode into an alert.

## Consequences

### Positive
- The "neglect six months" test has a written definition of done, per
  host, checkable in one ADR.
- Resource ceilings fail loudly (quota → failed job → Telegram) instead
  of eating a NAS silently.

### Negative
- woody now reboots (with an immediate repair reboot, outside any
  reboot window) when a failed unit follows an upgrade — xrdp sessions
  and services lose state once per distinct failure set. Accepted: no
  one depends on desktop continuity there.
- A deferred detection gap remains: a host that dies without any failed
  unit alerts nobody until a human eventually looks.

### Risks
- `configurationLimit >= 2` must hold on upgradeHealth hosts (ADR-0007
  risk); eval check `.#checks.*.upgrade-health` guards the module's
  presence/shape.
- The deferral must be revisited if the fleet (or the value of uptime)
  grows — the synthesis page is the follow-up entry point.
