"""
Pipeline ETL — Suivi des taux de change du Franc CFA (XOF)
Extract → Transform → Load → Visualisation
"""

import requests
import pandas as pd
import sqlite3
from datetime import datetime
import matplotlib.pyplot as plt
import os

DB_PATH = "data/exchange_rates.db"
API_URL = "https://open.er-api.com/v6/latest/USD"  # Gratuit, sans clé API
TARGET_CURRENCIES = ["XOF", "EUR", "GBP", "CNY", "NGN", "GHS"]


def extract() -> dict:
    """Récupère les taux de change en temps réel depuis l'API."""
    print("[EXTRACT] Récupération des taux de change...")
    response = requests.get(API_URL, timeout=10)
    response.raise_for_status()
    data = response.json()
    print(f"[EXTRACT] {len(data['rates'])} devises récupérées.")
    return data


def transform(raw_data: dict) -> pd.DataFrame:
    """Filtre et structure les données en DataFrame propre."""
    print("[TRANSFORM] Nettoyage et structuration...")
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

    # Calcul dérivé : combien de XOF pour 1 unité de chaque devise
    xof_rate = df[df["target_currency"] == "XOF"]["rate"].values[0]
    df["rate_in_xof"] = df["rate"].apply(lambda x: round(xof_rate / x, 2) if x != 0 else None)

    print(f"[TRANSFORM] {len(df)} lignes prêtes.")
    return df


def load(df: pd.DataFrame):
    """Charge les données dans SQLite (historisation par append)."""
    print("[LOAD] Écriture en base de données...")
    os.makedirs("data", exist_ok=True)
    conn = sqlite3.connect(DB_PATH)
    df.to_sql("exchange_rates", conn, if_exists="append", index=False)
    conn.close()
    print(f"[LOAD] {len(df)} lignes ajoutées à {DB_PATH}")


def analyze_and_visualize():
    """Requête la base et génère un graphique de synthèse."""
    print("[ANALYZE] Génération du graphique...")
    conn = sqlite3.connect(DB_PATH)
    df = pd.read_sql("SELECT * FROM exchange_rates ORDER BY timestamp", conn)
    conn.close()

    latest = df[df["date"] == df["date"].max()]

    plt.figure(figsize=(10, 6))
    bars = plt.bar(latest["target_currency"], latest["rate_in_xof"], color="#059669")
    plt.title(f"Valeur en XOF (Franc CFA) — {latest['date'].iloc[0]}", fontsize=14, fontweight="bold")
    plt.ylabel("Montant en XOF")
    plt.xlabel("Devise")

    for bar in bars:
        height = bar.get_height()
        plt.text(bar.get_x() + bar.get_width() / 2, height, f'{height:,.0f}',
                  ha='center', va='bottom', fontsize=10)

    plt.tight_layout()
    os.makedirs("output", exist_ok=True)
    plt.savefig("output/xof_rates_latest.png", dpi=150)
    print("[ANALYZE] Graphique sauvegardé : output/xof_rates_latest.png")


def run_pipeline():
    print("=" * 50)
    print("DÉBUT DU PIPELINE —", datetime.now().isoformat())
    print("=" * 50)

    raw = extract()
    df = transform(raw)
    load(df)
    analyze_and_visualize()

    print("=" * 50)
    print("PIPELINE TERMINÉ AVEC SUCCÈS")
    print("=" * 50)


if __name__ == "__main__":
    run_pipeline()