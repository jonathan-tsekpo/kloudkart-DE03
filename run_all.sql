-- =====================================================================
-- run_all.sql — rebuild Kloud Kart from the supplied extract, top to bottom
-- Run from the repository root (Docker sees it as /lab):
--   docker exec -w /lab -i kloudkart psql -U postgres -f run_all.sql > evidence/run_all_results.txt
-- Then:
--   python race_test.py > evidence/race_test_results.txt
--   docker exec -w /lab -i kloudkart psql -U postgres -f sql/measure_performance.sql > evidence/performance_results.txt
-- =====================================================================
\set ON_ERROR_STOP on

\echo '== 1. schema (supplied, unmodified) =='
\ir schema.sql
\echo '== 2. load (supplied, unmodified) =='
\ir load.sql
\echo '== 3. diagnosis of the original data =='
\ir sql/01_integrity_checks.sql
\echo '== 4. schema changes =='
\ir sql/03_schema_changes.sql
\echo '== 5. audit trail =='
\ir sql/04_audit_trail.sql
\echo '== 6. place_order =='
\ir sql/05_place_order.sql
\echo '== 7. reports =='
\ir sql/06_reports.sql
\echo '== 8. indexes =='
\ir sql/07_indexes.sql
\echo '== 9. improvement: data_health =='
\ir sql/08_improvement.sql

\echo '== Done. Data health after the changes: =='
SELECT * FROM data_health;
