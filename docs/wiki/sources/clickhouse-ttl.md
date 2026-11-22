# Source: ClickHouse — MergeTree TTL

- URL: https://clickhouse.com/docs/en/guides/developer/ttl (now
  `/docs/concepts/features/operations/delete/ttl`)
- Captured: 2026-11-04
- Type: official docs (ClickHouse Inc.)
- Versions: `latest`; syntax stable across recent releases.

## Key extracts

- TTL can delete rows/columns, move data between storage volumes, or roll up
  data into aggregations.
- **Deletion is not immediate**: expired rows are removed **only during
  merges**. `merge_with_ttl_timeout` defaults to **14400 s (4 h)**, i.e. TTL
  is applied at least every 4 hours on an actively merging table;
  `merge_with_recompression_ttl_timeout` has the same default.
- Best practice: partition by the same time field used in the TTL expression
  and align granularity with the TTL period (day partitions for days/weeks,
  month partitions for months/years), so ClickHouse can **drop whole
  partitions** instead of rewriting parts row-by-row.
- Column TTL replaces expired values with the type default and removes the
  column from the part once all values expire.

## Relevance

ClickHouse TTL is cheap at the partition level but has a multi-hour lag and
needs free disk headroom for merges. On woody (~11 GiB free) both the lag and
merge amplification matter.

## Caveats

- Merge scheduling is background and load-dependent; a quiet table can retain
  expired data longer than 4 h.
