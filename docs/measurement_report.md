# Report and rollup response-time report

## Target

From the brief: the Monday customer-spending report "in seconds on an ordinary laptop"; low-stock visibility rolled up through the category tree "in a couple of seconds".

## Method

- **Hardware / container spec:** HP ProBook 450 G8 Notebook PC; 11th Gen Intel Core i7-1165G7 @ 2.80 GHz; 31.7 GB RAM; Windows, Docker Desktop; PostgreSQL 18 in a container, `max_connections=500`, all other settings default. Full supplied extract: 159,384 orders, 336,559 order lines, 282,352 movements, 40,420 customers, 4,023 products, 94 categories.
- **What was timed:** server execution time reported by `EXPLAIN (ANALYZE, BUFFERS)`, from the start of execution to the last row produced (excludes network transfer to the client); refresh and insert timings from psql `\timing`, from statement sent to completion.
- **Runs, warm or cold, and which figure is reported:** the script was run twice; figures are from the second (warm-cache) run, one execution per scenario. Median and p95 therefore equal the single measured value.
- **How to reproduce:** `docker exec -w /lab -i kloudkart psql -U postgres -f sql/measure_performance.sql > evidence/performance_results.txt` — the script removes the project's indexes, runs `ANALYZE`, measures, rebuilds the indexes, runs `ANALYZE`, and measures again.

## Results

| Scenario | Runs | Median | p95 | Worst | Target met? |
|---|---|---|---|---|---|
| Monday report, precomputed (what Adwoa reads) | 1 | 5.2 ms | 5.2 ms | 5.2 ms | Yes |
| Top 100, precomputed | 1 | 6.5 ms | 6.5 ms | 6.5 ms | Yes |
| Monday report, computed live (with index) | 1 | 621.3 ms | 621.3 ms | 621.3 ms | Yes |
| Low-stock rollup, whole tree | 1 | 23.9 ms | 23.9 ms | 23.9 ms | Yes |
| Weekly refresh, concurrent (readers not blocked) | 1 | 2,833 ms | 2,833 ms | 2,833 ms | n/a (runs before Adwoa starts) |
| Flash sale: 400 buyers, 50 units (`race_test.py` Test 2) | 3 | 4.88 s | — | 12.69 s (cold start) | Yes — exactly 50 sold, 0 errors, every run |

## Before / after

| Query / stage | Before | After | Change |
|---|---|---|---|
| Monday report, computed live | 973.2 ms | 621.3 ms | −36% |
| Monday report, live → precomputed read | 621.3 ms | 5.2 ms | ~120× faster |
| One customer's running totals | 42.9 ms | 0.44 ms | ~97× faster |
| One product's audit trail | 27.0 ms | 0.50 ms | ~54× faster |
| Low-stock rollup | 33.7 ms | 23.9 ms | ~29% faster |
| Write cost: insert 1,000 orders | 6.6 ms | 5.3 ms | no measurable write cost |
| Refresh: plain vs concurrent | 895 ms | 2,833 ms | concurrent ~3.2× slower, but never blocks readers |

"Before" = only primary keys (the database as supplied). "After" = the four indexes in `sql/07_indexes.sql`.

## Caveats

- One execution per performance scenario; repeated runs would give a true median and p95. The flash-sale test was run three times.
- Adwoa's original 40-minute query was not supplied, so there is no like-for-like comparison with it.
- The live report's final ranking sort spills ~3.6 MB to disk; more working memory for the refresh session would remove it (server settings were left as found).
- Measured on a laptop in Docker, not on Kloud Kart's server; not tested above 400 simultaneous buyers.
