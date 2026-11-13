"""
Backfill — ten years of daily exchange rates for the SQL analysis layer.

The live pipeline (pipeline.py) only sees today's rates. To analyse trends,
this script loads the historical reference rates published by the European
Central Bank (through the free Frankfurter API) into the raw table
`exchange_rates_history`, in the same shape as the pipeline's `exchange_rates`.

The ECB does not publish XOF, but the CFA franc has a fixed parity with the
euro (1 EUR = 655.957 XOF since 1999), so XOF per USD is derived from EUR per USD.
NGN and GHS are not published by the ECB: their history only comes from the
live pipeline.

Usage:
    python scripts/backfill_history.py            # 2016-01-01 → today
    python scripts/backfill_history.py 2020-01-01 # custom start date
"""

import os
import sys
from datetime import date

import pandas as pd
import requests
from dotenv import load_dotenv
from requests.adapters import HTTPAdapter
from sqlalchemy import create_engine, text
from urllib3.util.retry import Retry

load_dotenv()

API_URL = "https://api.frankfurter.dev/v1/{start}..{end}"
CURRENCIES = ["EUR", "GBP", "CNY"]
XOF_PER_EUR = 655.957  # fixed parity of the CFA franc (BCEAO)
TABLE = "exchange_rates_history"


def get_engine():
    url = (
        f"postgresql://{os.getenv('DB_USER')}:{os.getenv('DB_PASSWORD')}"
        f"@{os.getenv('DB_HOST')}:{os.getenv('DB_PORT')}/{os.getenv('DB_NAME')}"
    )
    return create_engine(url)


def http_session() -> requests.Session:
    """Retries transient network errors (connection resets, 429, 5xx)."""
    retry = Retry(total=5, backoff_factor=2, status_forcelist=[429, 500, 502, 503, 504])
    session = requests.Session()
    session.mount("https://", HTTPAdapter(max_retries=retry))
    return session


def extract(start: date, end: date) -> dict:
    """Daily USD-based rates between two dates, one call per calendar year."""
    rates: dict = {}
    session = http_session()
    for year in range(start.year, end.year + 1):
        first = max(start, date(year, 1, 1))
        last = min(end, date(year, 12, 31))
        response = session.get(
            API_URL.format(start=first.isoformat(), end=last.isoformat()),
            params={"base": "USD", "symbols": ",".join(CURRENCIES)},
            timeout=30,
        )
        response.raise_for_status()
        # The API answers with the last trading day before `first` when `first`
        # is a holiday; drop it so a re-run never duplicates rows.
        year_rates = {d: r for d, r in response.json()["rates"].items() if d >= first.isoformat()}
        rates.update(year_rates)
        print(f"[EXTRACT] {year}: {len(year_rates)} trading days")
    return rates


def transform(rates: dict) -> pd.DataFrame:
    """Same columns as the live pipeline, plus the XOF row derived from the peg."""
    rows = []
    for day, values in sorted(rates.items()):
        xof_per_usd = values["EUR"] * XOF_PER_EUR
        day_rates = {**values, "XOF": xof_per_usd}
        for currency, rate in day_rates.items():
            rows.append({
                "date": day,
                "timestamp": f"{day}T15:00:00",  # ECB reference rates are set at 16:00 CET
                "base_currency": "USD",
                "target_currency": currency,
                "rate": round(rate, 6),
                "rate_in_xof": round(xof_per_usd / rate, 2),
            })
    return pd.DataFrame(rows)


def load(df: pd.DataFrame, start: date):
    """Idempotent: rows from `start` onwards are replaced, earlier ones kept."""
    engine = get_engine()
    with engine.begin() as conn:
        conn.execute(text(f"""
            CREATE TABLE IF NOT EXISTS {TABLE} (
                date            TEXT,
                timestamp       TEXT,
                base_currency   TEXT,
                target_currency TEXT,
                rate            DOUBLE PRECISION,
                rate_in_xof     DOUBLE PRECISION
            )
        """))
        conn.execute(text(f"DELETE FROM {TABLE} WHERE date >= :start"), {"start": start.isoformat()})
        df.to_sql(TABLE, conn, if_exists="append", index=False)
    engine.dispose()
    print(f"[LOAD] {len(df)} rows written to {TABLE}")


if __name__ == "__main__":
    start = date.fromisoformat(sys.argv[1]) if len(sys.argv) > 1 else date(2016, 1, 1)
    load(transform(extract(start, date.today())), start)
