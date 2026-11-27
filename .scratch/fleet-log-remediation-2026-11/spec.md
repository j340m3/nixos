# Fleet log remediation — 2026-11-27

Status: in progress. Round 8 of the log sweep
([synthesis](../../docs/wiki/syntheses/log-remediation.md)); the four
repo-fixable defects are in the working tree, the open items below need host
or operator access.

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

## Open items

- [01 — pricklepants offline](issues/01-pricklepants-offline.md)
- [02 — mrpotatohead hourly upgrade failure](issues/02-mrpotatohead-check-sshd-config.md)
- mrpotatohead postgres/Filen backup broken pipe + nextcloud plugin update
  (P7): needs `df`, the unit journal and the rclone log from the host.
- immich ML connect timeouts (P8): capacity, parked.

## Verification

`just check` green on every host; `slinky` skipped (aarch64). Nothing is
committed yet — another agent is reworking the RNS shim in the same tree.
