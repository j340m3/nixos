# 17 — Monitoring and alerts

Type: task
Status: open
Blocked by: 09, 10, 11, 12, 16

## Goal

Make storage, backup and offsite failures visible in Prometheus/Grafana and
Telegram.

## Work

1. Scrape `bullseye` node_exporter from `woody` (`10.0.0.9:9100`).
2. Add ZFS metrics for pool capacity, health, scrub state and errors, using a
   ZFS exporter or a textfile collector.
3. Ensure `smartd` reports failures and reallocated sectors.
4. Add borg job, prune/compact and `borg check` failure alerts.
5. Add rsyslog receiver health and log-volume alerts.
6. Add a stale/failed offsite pull alert for the DS214.
7. Add capacity alerts at 80% and 90%; keep UPS status deferred with the UPS.
8. Add a small Grafana dashboard for pool, borg, rsyslog and offsite status.

## Acceptance

- Prometheus shows `bullseye` up and ZFS metrics present.
- A simulated borg failure and a simulated offsite stale condition alert in
  Telegram.
- Capacity thresholds and SMART/scrub failures are visible.
- The dashboard shows the storage host's health at a glance.

## References

- Spec §5.5, §9.
- ADR-0012 (neglect tolerance).
