-- Runs the whole SQL layer in order, from any folder:
--   psql -d xof_pipeline -f sql/run_all.sql
-- (\ir resolves each file relative to this script, not to the current folder.)
\set ON_ERROR_STOP on
\ir 01_schema.sql
\ir 02_transform.sql
\ir 03_views.sql
\ir 05_quality_checks.sql
\ir 04_analysis.sql
