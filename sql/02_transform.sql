-- =============================================================================
-- 02 — Raw → clean (idempotent, safe to re-run after every pipeline run)
--
-- * merges the two raw sources and tags each row with its origin;
-- * keeps a single value per currency and day: ECB reference rates first,
--   then the latest live snapshot of the day (the pipeline can run several
--   times a day);
-- * adds the US dollar itself, which the API uses as base and never lists;
-- * upserts into fx_rate, so corrected source data overwrites old values.
-- =============================================================================

WITH raw AS (
    SELECT date, timestamp, target_currency, rate, rate_in_xof, 'ecb' AS source, 1 AS priority
    FROM exchange_rates_history
    UNION ALL
    SELECT date, timestamp, target_currency, rate, rate_in_xof, 'open_er_api', 2
    FROM exchange_rates
),
best AS (
    SELECT DISTINCT ON (date, target_currency)
           date::date            AS rate_date,
           target_currency::char(3) AS currency_code,
           rate                  AS per_usd,
           rate_in_xof           AS xof_per_unit,
           source
    FROM raw
    WHERE rate > 0
      AND rate_in_xof > 0
      AND target_currency IN (SELECT code FROM currency)
    ORDER BY date, target_currency, priority, timestamp DESC
),
with_usd AS (
    SELECT * FROM best
    UNION ALL
    -- 1 USD is worth "XOF per USD" francs: the XOF row's rate.
    SELECT rate_date, 'USD', 1, per_usd, source
    FROM best
    WHERE currency_code = 'XOF'
)
INSERT INTO fx_rate (rate_date, currency_code, per_usd, xof_per_unit, source)
SELECT rate_date, currency_code, per_usd, xof_per_unit, source
FROM with_usd
ON CONFLICT (rate_date, currency_code) DO UPDATE
SET per_usd      = EXCLUDED.per_usd,
    xof_per_unit = EXCLUDED.xof_per_unit,
    source       = EXCLUDED.source,
    loaded_at    = now()
WHERE (fx_rate.per_usd, fx_rate.xof_per_unit, fx_rate.source)
      IS DISTINCT FROM (EXCLUDED.per_usd, EXCLUDED.xof_per_unit, EXCLUDED.source);
