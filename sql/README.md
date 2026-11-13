# SQL analysis layer — ten years of the CFA franc

Final project of the **[Complete SQL Bootcamp](http://ude.my/UC-5055b9d6-7ad5-4651-871e-822e20d7e5dc)** (Udemy, November 2026),
built on top of this repository's ETL pipeline.

The Python pipeline collects exchange rates; this folder turns them into a clean
PostgreSQL model and answers concrete questions about the CFA franc (XOF) with SQL:
how much has it moved against the dollar, the pound and the yuan since 2016,
when were the big shocks, and what did that cost an importer in Lomé?

## What it shows

| SQL feature | Where |
|---|---|
| Normalised schema, `CHECK` / `FOREIGN KEY` constraints, composite primary key, indexes | [`01_schema.sql`](01_schema.sql) |
| Idempotent ELT: `UNION ALL` of two sources, `DISTINCT ON` deduplication, `INSERT … ON CONFLICT DO UPDATE` | [`02_transform.sql`](02_transform.sql) |
| Window functions (`LAG`, moving average, rolling `STDDEV`), view, materialised view | [`03_views.sql`](03_views.sql) |
| CTEs, `LATERAL` joins, `RANK`, gaps-and-islands, running minimum, `CORR`, ordered `ARRAY_AGG` | [`04_analysis.sql`](04_analysis.sql) |
| Data quality tests (peg check, completeness, duplicates, gaps, outliers, freshness) | [`05_quality_checks.sql`](05_quality_checks.sql) |

## Data

| Source | Currencies | Period | Loaded by |
|---|---|---|---|
| European Central Bank reference rates (via the free [Frankfurter API](https://frankfurter.dev)) | USD, EUR, GBP, CNY | 2016 → today, every trading day | [`scripts/backfill_history.py`](../scripts/backfill_history.py) |
| [open.er-api.com](https://www.exchangerate-api.com/docs/free) | + NGN, GHS | each run of the live pipeline | [`pipeline.py`](../pipeline.py) |

The ECB does not publish the CFA franc, but XOF is pegged to the euro
(1 EUR = 655.957 XOF since 1999): XOF per dollar is derived from EUR per dollar,
and quality check n° 1 verifies the parity on every row.

Model: `currency` (reference table) and `fx_rate` (one row per currency and day,
`xof_per_unit` = how many francs one unit of the currency is worth).
About 14,000 rows after the backfill.

## Run it

```bash
# 1. raw data (PostgreSQL credentials in .env, see the main README)
python scripts/backfill_history.py      # ~11,000 rows, 2016 → today
python pipeline.py                       # today's live rates, incl. NGN and GHS

# 2. SQL layer (from the project root)
psql -U postgres -d xof_pipeline -f sql/run_all.sql   # schema → transform → views → checks → analysis
```

On Windows, `psql` is often not on the PATH; call it by its full path in PowerShell:

```powershell
& "C:\Program Files\PostgreSQL\18\bin\psql.exe" -U postgres -d xof_pipeline -f sql/run_all.sql
```

Every step is safe to re-run: the backfill replaces its own rows, the transform
upserts, the views are recreated.

## Results (run of 13 November 2026)

**Quality checks** — all pass; the single warning is a real event: the pound
fell 5.1 % against the franc on 24 June 2016, the day after the Brexit referendum.

**Latest values** (Q1)

| Currency | XOF for 1 unit | 30 days | 1 year |
|---|---:|---:|---:|
| USD | 592.64 | +1.14 % | +4.97 % |
| EUR | 655.94 | 0.00 % | 0.00 % |
| GBP | 784.80 | +0.96 % | +5.51 % |
| CNY | 88.65 | +1.26 % | +11.43 % |

**The dollar, year by year** (Q2, extract)

| Year | Open | Close | Change | Low | High | Volatility |
|---|---:|---:|---:|---:|---:|---:|
| 2017 | 626.81 | 546.95 | −12.74 % | 543.91 | 631.64 | 7.29 % |
| 2022 | 577.68 | 615.00 | +6.46 % | 572.19 | 685.80 | 10.17 % |
| 2025 | 635.56 | 558.26 | −12.16 % | 554.16 | 643.22 | 7.83 % |

**Findings**

- **The franc's biggest fall** (Q5): from 525.06 XOF per dollar on 15 February 2018 to
  685.80 on 28 September 2022, the dollar gained **30.6 %** against the CFA franc.
  Against the yuan the franc lost 22.4 % (2020 → 2022), against the pound 12.9 %.
- **2022 was the costliest year for importers** (Q7): 1,000 USD of goods cost
  623,846 XOF on average, **69,289 XOF more than in 2021**.
- **Largest one-day move** (Q3): −3.43 % for the dollar on 11 November 2022, the day
  after US inflation figures came in below expectations; second, +2.92 % on 24 June 2016 (Brexit).
- **The yuan follows the dollar** (Q6): their daily moves against the franc have a
  correlation of 0.85, against 0.18 between the pound and the dollar.
- **Rising streaks** (Q4): the dollar never rose more than 8 trading days in a row
  (2–11 August 2021).
