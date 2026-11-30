# 11 — Borg server and repository migration

Type: task
Status: open
Blocked by: 10

## Goal

Move the fleet's borg server from `woody` to `bullseye` without losing archive
history, and switch clients one at a time.

## Work

1. Configure `services.borgbackup.repos` under `/srv/nas/borg/<repo>` for the
   generic hosts `lenny`, `rex`, `zurg`, `slinky`, `buzz`, `woody` and the
   special repos `minetest`, `minecraft-bedrock`, `pricklepants`.
2. Keep append-only forced commands
   (`borg serve --restrict-to-repository . --append-only`) and the existing
   50 GB per-host quota initially. Raise the `woody` quota if its first archives
   approach it.
3. Install the client public keys under
   `secrets/common/ssh/<client>/borg:<client>.pub`; add `woody` to
   `backupHosts`.
4. Add the weekly prune/compact job
   (`--keep-within 90d --keep-daily 7 --keep-weekly 4`) and a weekly
   `borg check`, both with Telegram failure alerts.
5. Add `nas-filen-copy` on `bullseye`: copy `/srv/nas/borg` to
   `filen:backup/nas-borgbackup` daily with no deletes, using sops
   `filen/postgres.conf`.
6. Move the `pricklepants` RNS bridge (`rnsh-borg`) and its repository to
   `bullseye`; keep the ADR-0017 scoping and sandbox.
7. Migrate the repositories: stop writes during the raw copy, copy the existing
   repos to `/srv/nas/borg`, and run `borg check` on each. Keep the old
   Synology copy read-only.
8. Switch each client's repo to `borg@10.0.0.9:<repo>` one host at a time;
   verify a new archive and a sample restore before moving the next client.

## Acceptance

- Every repository passes `borg check`.
- Each switched client produces a new archive on `bullseye`.
- A sample file restore from each repository succeeds.
- `borg-prune`, `borg check` and `nas-filen-copy` run on schedule and alert on
  failure.
- The old Synology repositories remain read-only until every client is verified.
- `woody` no longer runs `borg-server` after the last client switches.

## References

- Spec §5.1, §8 phase 1.
- ADR-0017 for the RNS bridge.
- Ticket 06 (woody offload), ticket 07 (migration).
