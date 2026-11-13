-- =============================================================================
-- 05 — Data quality checks
--
-- One row per check: the number of offending rows and PASS / FAIL (or WARN
-- for checks that flag unusual values rather than errors). Run after every
-- load; a FAIL means the data should not be used before investigation.
-- =============================================================================

WITH checks AS (
    -- The CFA franc is pegged to the euro: 1 EUR must always be 655.957 XOF.
    SELECT 1 AS id, 'EUR/XOF parity holds (655.957 +/- 0.05)' AS check_name, 'FAIL' AS on_failure,
           COUNT(*) AS failures
    FROM fx_rate
    WHERE currency_code = 'EUR' AND ABS(xof_per_unit - 655.957) > 0.05

    UNION ALL
    -- Every ECB trading day must have the full set of currencies.
    SELECT 2, 'ECB days have USD, EUR, GBP, CNY and XOF', 'FAIL', COUNT(*)
    FROM (
        SELECT rate_date
        FROM fx_rate
        WHERE source = 'ecb'
        GROUP BY rate_date
        HAVING COUNT(*) FILTER (WHERE currency_code IN ('USD', 'EUR', 'GBP', 'CNY', 'XOF')) <> 5
    ) incomplete

    UNION ALL
    -- The API refreshes once a day: the same snapshot (timestamp + currency)
    -- must not be stored twice. If this fails on old data, run
    -- sql/maintenance/remove_raw_duplicates.sql once.
    SELECT 3, 'No duplicate raw snapshot', 'FAIL', COALESCE(SUM(n - 1), 0)
    FROM (
        SELECT COUNT(*) AS n
        FROM exchange_rates
        GROUP BY timestamp, target_currency
        HAVING COUNT(*) > 1
    ) duplicates

    UNION ALL
    -- No hole longer than 5 calendar days (Easter is the longest ECB closure).
    SELECT 4, 'No gap longer than 5 days in the USD series', 'FAIL', COUNT(*)
    FROM (
        SELECT rate_date - LAG(rate_date) OVER (ORDER BY rate_date) AS gap_days
        FROM fx_rate
        WHERE currency_code = 'USD'
    ) gaps
    WHERE gap_days > 5

    UNION ALL
    -- A daily move above 5 % is possible but rare enough to be checked by hand.
    SELECT 5, 'Daily moves under 5 % (USD, GBP, CNY)', 'WARN', COUNT(*)
    FROM v_fx_daily
    WHERE currency_code IN ('USD', 'GBP', 'CNY') AND ABS(daily_return_pct) > 5

    UNION ALL
    -- The latest rate must be recent: otherwise the pipeline has stopped.
    SELECT 6, 'Latest rate is at most 4 days old', 'FAIL',
           CASE WHEN MAX(rate_date) >= CURRENT_DATE - 4 THEN 0 ELSE 1 END
    FROM fx_rate
)
SELECT id,
       check_name,
       failures,
       CASE WHEN failures = 0 THEN 'PASS' ELSE on_failure END AS status
FROM checks
ORDER BY id;
