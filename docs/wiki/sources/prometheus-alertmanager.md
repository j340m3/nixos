# Source: Prometheus Alertmanager

- URL: https://prometheus.io/docs/alerting/latest/alertmanager/
- Captured: 2026-11-04
- Type: official docs (Prometheus project)
- Versions: Alertmanager 0.2x; feature set stable.

## Key extracts

- Alertmanager receives alerts from Prometheus-compatible senders and handles
  **deduplication, grouping, routing, silencing and inhibition**.
- Grouping collapses related alerts into one notification (group_by,
  group_wait, group_interval, repeat_interval), which is exactly what a daily
  digest / low-noise pager needs.
- Inhibition suppresses lower-severity alerts when a higher-severity one is
  firing.
- Native HA: replicas cluster via a gossip protocol and deduplicate
  notifications across the cluster.
- Receivers include Telegram (`telegram_configs`), email, webhook, Slack,
  PagerDuty, etc. Per-alert-name limits bound notification volume.

## Relevance

Alertmanager is the best available open-source "delivery brain" for this
fleet: Loki's ruler, Prometheus and custom scripts can all send to it, and it
can own Telegram routing, grouping and inhibition. It is a single small Go
binary, so it fits woody's RAM far better than a full log stack.

## Caveats

- Alertmanager routes notifications; it does not generate periodic reports or
  digests by itself. A digest still needs a scheduled query/script that emits
  an alert or a direct Telegram message.
- HA clustering protects notification delivery, not the log store.
