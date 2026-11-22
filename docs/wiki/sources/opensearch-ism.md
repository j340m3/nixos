# Source: OpenSearch — Index State Management (ISM)

- URL: https://docs.opensearch.org/latest/im-plugin/ism/index/
- Captured: 2026-11-04
- Type: official docs (OpenSearch Project)
- Versions: `latest` (OpenSearch 3.x). ISM behaviour is long-standing but
  policy defaults should be re-checked per release.

## Key extracts

- ISM is a policy state machine over indices: states, transitions, actions
  (e.g. rollover, delete), and a job scheduler.
- The scheduler runs every **5 minutes** by default
  (`plugins.index_state_management.job_interval`, minutes).
- ISM jobs **do not run while cluster state is red** — retention stalls if the
  cluster is unhealthy and disk is full.
- `ism_template` applies only to indices created **after** the template is
  attached; existing indices need the policy applied explicitly.
- Policies are per-index/per-alias; retention is therefore an index-lifecycle
  concern, not a per-stream setting.

## Relevance

For an Elastic/OpenSearch-backed stack (Graylog or raw + Dashboards), correct
retention depends on ISM being configured and the cluster staying green.
That is a lot of moving parts for a 10-host fleet on one small host.

## Caveats

- ISM is an OpenSearch plugin; Elasticsearch uses ILM with different
  semantics. Do not port policies across.
