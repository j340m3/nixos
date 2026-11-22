# Source: Graylog compatibility matrix and index model

- URLs:
  - https://go2docs.graylog.org/current/downloading_and_installing_graylog/compatibility_matrix.htm
    (rendered via https://r.jina.ai/; the site requires JS)
  - https://github.com/Graylog2/graylog2-server/issues/22662
  - https://raw.githubusercontent.com/Graylog2/documentation/4.2/pages/configuration/index_model.rst
- Captured: 2026-11-04
- Type: vendor compatibility matrix + GitHub issue + docs source
- Versions: Graylog 6.1.x vs 7.2.x; OpenSearch 1.1–2.15 vs 3.x. Index-model
  text is from the 4.2 docs branch (the last public docs branch), so treat
  retention wording as version-sensitive.

## Key extracts

- **Graylog 6.1.x supports OpenSearch 1.1.x through 2.15.x at most**, and
  MongoDB 5.0.7–7.x. It does **not** support OpenSearch 3.x.
- OpenSearch 3.x support starts at **Graylog 7.2.x** (max tested 3.7.x), and
  only for new installs or upgrades that contain no pre-2.0 indices.
- GitHub issue #22662 (open, created 2025-05-22) tracks the 3.x gap; a
  2026-08-25 comment quotes the docs warning: "Do not install or upgrade to
  OpenSearch 3.0+! It is not supported. Doing so will break your instance!"
- Index model: Graylog maintains one alias per index set pointing at the
  write-active index; rotation criteria are document count, index size or
  index age. A background task rotates and atomically switches the alias.
- Retention: a maximum number of indices per index set; the oldest indices
  are **closed, deleted or exported** depending on the retention strategy.
  Deletion runs on the master node in a background thread. Export/archiving
  is the paid-edition path.

## Relevance

The candidate "Graylog 6.1.8 + OpenSearch 3.5" combination is **unsupported**
and documented as breaking the instance. Any Graylog evaluation must either
pin OpenSearch ≤2.15 with Graylog 6.1, or move to Graylog 7.2+ (a much newer,
different support surface).

## Caveats

- Compatibility matrices are vendor claims; the issue confirms the practical
  failure mode but is not a controlled test.
- Graylog Open is source-available; confirm licence terms before relying on
  it (see synthesis open uncertainties).
