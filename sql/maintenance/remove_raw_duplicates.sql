-- =============================================================================
-- One-off cleanup: duplicate snapshots in the raw table `exchange_rates`
--
-- Before the pipeline skipped already-loaded snapshots, running it twice the
-- same day stored the API's daily snapshot twice (quality check n° 3 FAILs).
-- This keeps one row per (timestamp, currency) and deletes the extra copies.
-- The clean table fx_rate is not affected: the transform already deduplicates.
--
--   psql -U postgres -d xof_pipeline -f sql/maintenance/remove_raw_duplicates.sql
-- =============================================================================

BEGIN;

-- What will be deleted.
SELECT timestamp, target_currency, COUNT(*) - 1 AS extra_copies
FROM exchange_rates
GROUP BY timestamp, target_currency
HAVING COUNT(*) > 1
ORDER BY timestamp, target_currency;

-- Keep the first physical copy of each (timestamp, currency), delete the rest.
DELETE FROM exchange_rates a
USING exchange_rates b
WHERE a.timestamp = b.timestamp
  AND a.target_currency = b.target_currency
  AND a.ctid > b.ctid;

COMMIT;
