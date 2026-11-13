-- =============================================================================
-- 03 — Analysis views
--
-- v_fx_daily     one row per currency and trading day, with the daily return,
--                a 30-day moving average and a 30-day rolling volatility.
-- mv_fx_monthly  monthly open / close / average / range per currency.
--                Materialised because it scans the whole history; refresh it
--                after each load: REFRESH MATERIALIZED VIEW mv_fx_monthly;
-- =============================================================================

CREATE OR REPLACE VIEW v_fx_daily AS
WITH returns AS (
    SELECT rate_date,
           currency_code,
           xof_per_unit,
           LAG(xof_per_unit) OVER w                          AS previous_xof,
           100 * (xof_per_unit / LAG(xof_per_unit) OVER w - 1) AS daily_return_pct
    FROM fx_rate
    WHERE currency_code <> 'XOF'  -- 1 XOF is always 1 XOF
    WINDOW w AS (PARTITION BY currency_code ORDER BY rate_date)
)
SELECT rate_date,
       currency_code,
       xof_per_unit,
       previous_xof,
       ROUND(daily_return_pct, 4)                                   AS daily_return_pct,
       ROUND(AVG(xof_per_unit) OVER last_30, 4)                     AS moving_avg_30d,
       ROUND(STDDEV_SAMP(daily_return_pct) OVER last_30, 4)         AS volatility_30d_pct
FROM returns
WINDOW last_30 AS (PARTITION BY currency_code ORDER BY rate_date
                   ROWS BETWEEN 29 PRECEDING AND CURRENT ROW);


DROP MATERIALIZED VIEW IF EXISTS mv_fx_monthly;
CREATE MATERIALIZED VIEW mv_fx_monthly AS
WITH monthly AS (
    SELECT DATE_TRUNC('month', rate_date)::date                      AS month,
           currency_code,
           COUNT(*)                                                  AS trading_days,
           (ARRAY_AGG(xof_per_unit ORDER BY rate_date))[1]           AS open_xof,
           (ARRAY_AGG(xof_per_unit ORDER BY rate_date DESC))[1]      AS close_xof,
           AVG(xof_per_unit)                                         AS avg_xof,
           MIN(xof_per_unit)                                         AS min_xof,
           MAX(xof_per_unit)                                         AS max_xof
    FROM fx_rate
    WHERE currency_code <> 'XOF'
    GROUP BY 1, 2
)
SELECT month,
       currency_code,
       trading_days,
       open_xof,
       close_xof,
       ROUND(avg_xof, 4)                                                       AS avg_xof,
       min_xof,
       max_xof,
       ROUND(100 * (close_xof / LAG(close_xof) OVER (PARTITION BY currency_code ORDER BY month) - 1), 2)
                                                                               AS change_vs_prev_month_pct
FROM monthly;

CREATE UNIQUE INDEX mv_fx_monthly_pk ON mv_fx_monthly (currency_code, month);
