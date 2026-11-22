# Source: Grafana — alerting, Telegram contact point, reporting

- URLs:
  - https://grafana.com/docs/grafana/latest/alerting/configure-notifications/manage-contact-points/integrations/configure-telegram/
  - https://grafana.com/docs/grafana/latest/dashboards/create-reports/
- Captured: 2026-11-04
- Type: official docs (Grafana Labs)
- Versions: Grafana 11/12-era `latest`; edition gating is the key fact.

## Key extracts

- Grafana OSS includes unified alerting with an embedded Alertmanager
  (grouping, inhibition, silences, notification policies) — this is the same
  conceptual model as Prometheus Alertmanager.
- Telegram contact point is supported; **message text is limited to 4096
  UTF-8 characters**, and truncation can fail when a non-`None` parse mode is
  set.
- **Scheduled reports (PDF/CSV) are a Grafana Enterprise feature** in
  self-managed Grafana; they require SMTP and the image renderer. Grafana OSS
  cannot schedule dashboard reports. Dashboards can be shared/exported
  manually, and alert notifications can carry a dashboard link, but that is
  not a recurring digest.
- Grafana's alerting is dashboard/query-oriented; there is no built-in
  "daily top-N errors per host" report without building the query and the
  delivery yourself.

## Relevance

Grafana is already deployed on woody, so alert routing has near-zero
marginal cost. But a good daily digest cannot be produced by OSS Grafana
reporting; it must come from Alertmanager notifications or a custom script.

## Caveats

- Edition gating changes between releases; confirm against the deployed
  Grafana version.
- The 4096-character Telegram limit is a hard API limit, not a Grafana
  setting.
