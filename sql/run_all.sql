-- Runs the whole SQL layer in order (from this folder):
--   psql -d xof_pipeline -f run_all.sql
\set ON_ERROR_STOP on
\i 01_schema.sql
\i 02_transform.sql
\i 03_views.sql
\i 05_quality_checks.sql
\i 04_analysis.sql
