# 12 — rsyslog receiver on bullseye

Type: task
Status: open
Blocked by: 09, 10

## Goal

Move the rsyslog receiver and archive to `bullseye`, so logs no longer depend on
a `woody`-to-NFS olddir hop.

## Work

1. Parameterize `modules/services/loghost.nix` so the receiver can run on
   `bullseye` with archive root `/srv/nas/rsyslog`; keep it usable on `woody`
   during the transition.
2. Enable the receiver on `bullseye`; write per-host logs under
   `/srv/nas/rsyslog/<host>/`.
3. Configure senders with a local disk-assisted queue:

   ```
   $ActionQueueType LinkedList
   $ActionQueueFileName bullseye-forward
   $ActionResumeRetryCount -1
   $ActionQueueSaveOnShutdown on
   ```

4. Point LAN senders at the `bullseye` LAN name and mesh senders at
   `10.0.0.9`; allow `514/tcp` and `514/udp` from LAN and mesh.
5. Copy the existing archive from the Synology/`woody` path into
   `/srv/nas/rsyslog` before retiring the old receiver. Keep the old copy
   read-only until verified.
6. Keep the existing weekly rotation and 8-week history unless volume forces a
   change. Log analysis remains a later layer.

## Acceptance

- A test message from a LAN host and a mesh host appears under
  `/srv/nas/rsyslog`.
- Senders buffer and replay after a short `bullseye` outage.
- Old logs are readable on `bullseye`; the old receiver can be stopped.
- `log-watchdog` and alerts still work.

## References

- Spec §5.2, §8 phase 2.
- Ticket 07 (data placement).
