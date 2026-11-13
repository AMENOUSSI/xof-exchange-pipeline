-- =============================================================================
-- 04 — Analysis: what ten years of data say about the CFA franc
--
-- Every amount is "how many XOF for one unit of the currency": when the number
-- goes up, the CFA franc has lost value against that currency.
-- =============================================================================


-- Q1. Latest value of each currency, and change over 30 days and one year.
--     LATERAL picks, for each currency, the last trading day on or before the
--     target date (weekends and holidays have no rate).
WITH latest AS (
    SELECT DISTINCT ON (currency_code) currency_code, rate_date, xof_per_unit
    FROM fx_rate
    WHERE currency_code <> 'XOF'
    ORDER BY currency_code, rate_date DESC
)
SELECT l.currency_code,
       l.rate_date                                            AS as_of,
       l.xof_per_unit                                         AS xof,
       ROUND(100 * (l.xof_per_unit / m.xof_per_unit - 1), 2)  AS change_30d_pct,
       ROUND(100 * (l.xof_per_unit / y.xof_per_unit - 1), 2)  AS change_1y_pct
FROM latest l
LEFT JOIN LATERAL (
    SELECT xof_per_unit FROM fx_rate
    WHERE currency_code = l.currency_code AND rate_date <= l.rate_date - INTERVAL '30 days'
    ORDER BY rate_date DESC LIMIT 1
) m ON true
LEFT JOIN LATERAL (
    SELECT xof_per_unit FROM fx_rate
    WHERE currency_code = l.currency_code AND rate_date <= l.rate_date - INTERVAL '1 year'
    ORDER BY rate_date DESC LIMIT 1
) y ON true
ORDER BY l.currency_code;


-- Q2. The dollar year by year: opening and closing price, yearly change,
--     range and annualised volatility (std. dev. of daily returns × √252).
SELECT EXTRACT(YEAR FROM rate_date)::int                          AS year,
       (ARRAY_AGG(xof_per_unit ORDER BY rate_date))[1]            AS open_xof,
       (ARRAY_AGG(xof_per_unit ORDER BY rate_date DESC))[1]       AS close_xof,
       ROUND(100 * ((ARRAY_AGG(xof_per_unit ORDER BY rate_date DESC))[1]
                  / (ARRAY_AGG(xof_per_unit ORDER BY rate_date))[1] - 1), 2) AS change_pct,
       MIN(xof_per_unit)                                          AS low_xof,
       MAX(xof_per_unit)                                          AS high_xof,
       ROUND(STDDEV_SAMP(daily_return_pct) * SQRT(252)::numeric, 2) AS volatility_pct
FROM v_fx_daily
WHERE currency_code = 'USD'
GROUP BY 1
ORDER BY 1;


-- Q3. The ten largest one-day moves of the dollar against the CFA franc.
SELECT RANK() OVER (ORDER BY ABS(daily_return_pct) DESC) AS rank,
       rate_date,
       previous_xof,
       xof_per_unit,
       daily_return_pct
FROM v_fx_daily
WHERE currency_code = 'USD' AND daily_return_pct IS NOT NULL
ORDER BY rank
LIMIT 10;


-- Q4. Longest streaks of consecutive daily rises of the dollar
--     ("gaps and islands": rows of the same streak share the same
--     difference between their overall row number and their row number
--     among rising days).
WITH flagged AS (
    SELECT rate_date,
           daily_return_pct > 0 AS rising,
           ROW_NUMBER() OVER (ORDER BY rate_date) AS rn
    FROM v_fx_daily
    WHERE currency_code = 'USD' AND daily_return_pct IS NOT NULL
),
islands AS (
    SELECT rate_date,
           rn - ROW_NUMBER() OVER (ORDER BY rate_date) AS island
    FROM flagged
    WHERE rising
)
SELECT MIN(rate_date) AS streak_start,
       MAX(rate_date) AS streak_end,
       COUNT(*)       AS rising_days
FROM islands
GROUP BY island
ORDER BY rising_days DESC, streak_start
LIMIT 5;


-- Q5. Largest depreciation of the CFA franc against each currency:
--     the biggest rise from a previous low (the mirror of a "maximum drawdown").
WITH running AS (
    SELECT currency_code,
           rate_date,
           xof_per_unit,
           MIN(xof_per_unit) OVER (PARTITION BY currency_code ORDER BY rate_date
                                   ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS low_so_far
    FROM fx_rate
    WHERE currency_code IN ('USD', 'GBP', 'CNY')
),
ranked AS (
    SELECT *,
           100 * (xof_per_unit / low_so_far - 1) AS rise_from_low_pct,
           ROW_NUMBER() OVER (PARTITION BY currency_code
                              ORDER BY xof_per_unit / low_so_far DESC) AS rn
    FROM running
)
SELECT r.currency_code,
       (SELECT MAX(f.rate_date) FROM fx_rate f
        WHERE f.currency_code = r.currency_code
          AND f.rate_date <= r.rate_date
          AND f.xof_per_unit = r.low_so_far)    AS low_date,
       r.low_so_far                             AS low_xof,
       r.rate_date                              AS peak_date,
       r.xof_per_unit                           AS peak_xof,
       ROUND(r.rise_from_low_pct, 2)            AS franc_depreciation_pct
FROM ranked r
WHERE rn = 1
ORDER BY franc_depreciation_pct DESC;


-- Q6. Do the currencies move together? Correlation of daily returns.
--     (The euro is left out: its rate in XOF is fixed, so it never moves.)
SELECT a.currency_code                                  AS currency_a,
       b.currency_code                                  AS currency_b,
       COUNT(*)                                         AS common_days,
       ROUND(CORR(a.daily_return_pct, b.daily_return_pct)::numeric, 3) AS correlation
FROM v_fx_daily a
JOIN v_fx_daily b
  ON b.rate_date = a.rate_date
 AND a.currency_code < b.currency_code
WHERE a.currency_code IN ('USD', 'GBP', 'CNY')
  AND b.currency_code IN ('USD', 'GBP', 'CNY')
GROUP BY 1, 2
ORDER BY correlation DESC;


-- Q7. What it means in practice: cost in XOF of a 1,000 USD import,
--     at each year's average rate.
WITH yearly AS (
    SELECT EXTRACT(YEAR FROM month)::int AS year,
           1000 * AVG(avg_xof)           AS cost
    FROM mv_fx_monthly
    WHERE currency_code = 'USD'
    GROUP BY 1
)
SELECT year,
       ROUND(cost)                                    AS cost_of_1000_usd_xof,
       ROUND(cost - LAG(cost) OVER (ORDER BY year))   AS vs_previous_year_xof
FROM yearly
ORDER BY year;
