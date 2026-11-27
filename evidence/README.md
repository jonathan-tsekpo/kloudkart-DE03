# Evidence

Raw output from running the scripts against a fresh load of the supplied extract.

| File | Produced by |
|---|---|
| `integrity_results.txt` | `sql/01_integrity_checks.sql` (original data) |
| `costing_results.txt` | `sql/02_costing_queries.sql` (original data) |
| `run_all_results.txt` | `run_all.sql` (full rebuild; ends with data health after the changes) |
| `race_test_results.txt` | `python race_test.py`, unmodified |
| `performance_results.txt` | `sql/measure_performance.sql` (second, warm-cache run) |
