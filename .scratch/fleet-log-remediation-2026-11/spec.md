# Fleet log remediation — 2026-11-27

Status: in progress. Round 8 of the log sweep
([synthesis](../../docs/wiki/syntheses/log-remediation.md)); the core fixes
are pushed as `42df478`, the P7 backup hardening is in the working tree, and
the open items below need host or operator access.

## Problem

The daily log watchdog and the `/persist/rsyslog` volumes still surface
failures that no one reads: a unit failing hourly for days, a backup job that
"passes" while leaving containers stopped, and a power-management loop that
produced 2.17M log lines in one day.

## Landed in this pass

- `artifact-publisher`: `--no-write-lock-file` on `nix flake metadata` and
  `nix build` (P1).
- jessie minecraft borg job: `/run/libpod` in `ReadWritePaths` (P2).
- zurg GNOME power: `locks` on both `sleep-inactive-*-type` keys (P3).
- `remote-builder`: drop the `root@pricklepants` authorized key (P4).
- `postgresqlBackup-*`: `preStart` mkdir on the mounted view + `onFailure`
  telegram alert (P7).

## Open items

- [01 — pricklepants offline](issues/01-pricklepants-offline.md)
- [02 — mrpotatohead hourly upgrade failure](issues/02-mrpotatohead-check-sshd-config.md)
- [03 — postgresqlBackup wrote nothing for six nights](issues/03-postgresql-backup-enoent.md)
  (P7; operator ran the live mkdir + manual dump, first success 11-27 17:18).
- nextcloud plugin update 05:00 (P7, upstream module): not investigated.
- immich ML connect timeouts (P8): capacity, parked.

## Verification

`just check` green on every host; `slinky` skipped (aarch64). Round-8 core
fixes are committed and pushed as `42df478`; the postgres hardening is in the
tree. Another agent is reworking the RNS shim in the same tree — do not touch
`modules/nix/per-system.nix` or the shim.
