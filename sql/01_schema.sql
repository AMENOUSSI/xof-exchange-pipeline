-- =============================================================================
-- 01 — Typed, normalised model
--
-- The raw tables written by Python (`exchange_rates` from the live pipeline,
-- `exchange_rates_history` from the backfill) store dates as text and repeat
-- one row per run. This schema is the clean layer the analysis queries use:
-- real types, one row per currency and day, constraints and indexes.
-- =============================================================================

-- Raw tables, created here too so the SQL layer runs on an empty database.
CREATE TABLE IF NOT EXISTS exchange_rates (
    date            TEXT,
    timestamp       TEXT,
    base_currency   TEXT,
    target_currency TEXT,
    rate            DOUBLE PRECISION,
    rate_in_xof     DOUBLE PRECISION
);

CREATE TABLE IF NOT EXISTS exchange_rates_history (LIKE exchange_rates);

-- Reference table: one row per tracked currency.
CREATE TABLE IF NOT EXISTS currency (
    code        CHAR(3)      PRIMARY KEY,
    name        TEXT         NOT NULL,
    region      TEXT         NOT NULL,
    -- Fixed parity with the euro, when there is one (XOF: 655.957 since 1999).
    eur_parity  NUMERIC(10,3)
);

-- Clean fact table: value of one unit of each currency, in XOF, per day.
CREATE TABLE IF NOT EXISTS fx_rate (
    rate_date      DATE          NOT NULL,
    currency_code  CHAR(3)       NOT NULL REFERENCES currency (code),
    per_usd        NUMERIC(18,6) NOT NULL CHECK (per_usd > 0),       -- units for 1 USD
    xof_per_unit   NUMERIC(14,4) NOT NULL CHECK (xof_per_unit > 0),  -- XOF for 1 unit
    source         TEXT          NOT NULL CHECK (source IN ('ecb', 'open_er_api')),
    loaded_at      TIMESTAMPTZ   NOT NULL DEFAULT now(),
    PRIMARY KEY (rate_date, currency_code)
);

-- The primary key already serves "one day, all currencies"; time series read
-- one currency over a period, hence the second index.
CREATE INDEX IF NOT EXISTS fx_rate_currency_date_idx ON fx_rate (currency_code, rate_date);

INSERT INTO currency (code, name, region, eur_parity) VALUES
    ('XOF', 'CFA franc (BCEAO)', 'West Africa (WAEMU)', 655.957),
    ('USD', 'US dollar',         'United States',       NULL),
    ('EUR', 'Euro',              'Euro area',           1),
    ('GBP', 'Pound sterling',    'United Kingdom',      NULL),
    ('CNY', 'Chinese yuan',      'China',               NULL),
    ('NGN', 'Nigerian naira',    'Nigeria (ECOWAS)',    NULL),
    ('GHS', 'Ghanaian cedi',     'Ghana (ECOWAS)',      NULL)
ON CONFLICT (code) DO NOTHING;
