"""
ETL Pipeline — CFA Franc (XOF) Exchange Rate Tracker
Extract -> Transform -> Load -> Visualization
"""

import requests
import pandas as pd
from sqlalchemy import create_engine, inspect, text
from datetime import datetime
import matplotlib.pyplot as plt
from dotenv import load_dotenv
import os

# Load environment variables from the .env file

load_dotenv()

DB_CONFIG = {
    "host": os.getenv("DB_HOST"),
    "port": os.getenv("DB_PORT"),
    "database": os.getenv("DB_NAME"),
    "user": os.getenv("DB_USER"),
    "password": os.getenv("DB_PASSWORD"),
}

# API endpoint for real-time exchange rates

API_URL = "https://open.er-api.com/v6/latest/USD"
TARGET_CURRENCIES = ["XOF", "EUR", "GBP", "CNY", "NGN", "GHS"]

# Creates a connection engine to the PostgreSQL database

def get_engine():
    url = f"postgresql://{DB_CONFIG['user']}:{DB_CONFIG['password']}@{DB_CONFIG['host']}:{DB_CONFIG['port']}/{DB_CONFIG['database']}"
    return create_engine(url)

# ETL pipeline steps

def extract() -> dict:
    """Fetches real-time exchange rates from the API."""
    print("[EXTRACT] Fetching exchange rates...")
    response = requests.get(API_URL, timeout=10)
    response.raise_for_status()
    data = response.json()
    print(f"[EXTRACT] {len(data['rates'])} currencies retrieved.")
    return data


def transform(raw_data: dict) -> pd.DataFrame:
    """Filters and structures the raw data into a clean DataFrame."""
    print("[TRANSFORM] Cleaning and structuring data...")
    timestamp = datetime.utcfromtimestamp(raw_data["time_last_update_unix"])

    rows = []
    for currency in TARGET_CURRENCIES:
        if currency in raw_data["rates"]:
            rows.append({
                "date": timestamp.strftime("%Y-%m-%d"),
                "timestamp": timestamp.isoformat(),
                "base_currency": "USD",
                "target_currency": currency,
                "rate": raw_data["rates"][currency],
            })

    df = pd.DataFrame(rows)

    # Derived metric: how much XOF for 1 unit of each currency
    xof_rate = df[df["target_currency"] == "XOF"]["rate"].values[0]
    df["rate_in_xof"] = df["rate"].apply(lambda x: round(xof_rate / x, 2) if x != 0 else None)

    print(f"[TRANSFORM] {len(df)} rows ready.")
    return df


def load(df: pd.DataFrame):
    """Loads the data into PostgreSQL (append-only historization).

    The API refreshes its rates once a day, so running the pipeline twice the
    same day returns the same snapshot: it is skipped instead of duplicated.
    """
    print("[LOAD] Writing to PostgreSQL database...")
    engine = get_engine()
    snapshot = df["timestamp"].iloc[0]
    if inspect(engine).has_table("exchange_rates"):
        with engine.connect() as conn:
            already_loaded = conn.execute(
                text("SELECT 1 FROM exchange_rates WHERE timestamp = :ts LIMIT 1"),
                {"ts": snapshot},
            ).first()
        if already_loaded:
            print(f"[LOAD] Snapshot {snapshot} already loaded, nothing to add.")
            engine.dispose()
            return
    df.to_sql("exchange_rates", engine, if_exists="append", index=False)
    print(f"[LOAD] {len(df)} rows added to PostgreSQL (table exchange_rates)")
    engine.dispose()


def analyze_and_visualize():
    """Queries the database and generates a summary chart."""
    print("[ANALYZE] Generating chart...")
    engine = get_engine()
    df = pd.read_sql("SELECT * FROM exchange_rates ORDER BY timestamp", engine)

    latest = df[df["date"] == df["date"].max()]

    plt.figure(figsize=(10, 6))
    bars = plt.bar(latest["target_currency"], latest["rate_in_xof"], color="#059669")
    plt.title(f"XOF (CFA Franc) Value — {latest['date'].iloc[0]}", fontsize=14, fontweight="bold")
    plt.ylabel("Amount in XOF")
    plt.xlabel("Currency")

    for bar in bars:
        height = bar.get_height()
        plt.text(bar.get_x() + bar.get_width() / 2, height, f'{height:,.0f}',
                  ha='center', va='bottom', fontsize=10)

    plt.tight_layout()
    os.makedirs("output", exist_ok=True)
    plt.savefig("output/xof_rates_latest.png", dpi=150)
    print("[ANALYZE] Chart saved: output/xof_rates_latest.png")


def run_pipeline():
    print("=" * 50)
    print("PIPELINE STARTED —", datetime.now().isoformat())
    print("=" * 50)

    raw = extract()
    df = transform(raw)
    load(df)
    analyze_and_visualize()

    print("=" * 50)
    print("PIPELINE COMPLETED SUCCESSFULLY")
    print("=" * 50)


if __name__ == "__main__":
    run_pipeline()