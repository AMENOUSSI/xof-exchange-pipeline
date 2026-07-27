# 📊 XOF Exchange Rate Pipeline

An ETL pipeline that extracts, transforms, and historizes exchange rates for the CFA Franc (XOF) against major international and regional currencies (EUR, GBP, CNY, NGN, GHS).

## Architecture

```
API (open.er-api.com)
      │
      ▼
  EXTRACT   ── HTTP request, JSON parsing
      │
      ▼
 TRANSFORM  ── filtering target currencies, inverse rate calculation, DataFrame structuring
      │
      ▼
    LOAD     ── historization into PostgreSQL (append-only)
      │
      ▼
  ANALYZE    ── SQL query + chart generation (matplotlib)
```

## Tech Stack

- **Python** (pandas, requests, matplotlib, SQLAlchemy)
- **PostgreSQL** for historized storage
- **python-dotenv** for secure credential management
- **Public API**: [open.er-api.com](https://www.exchangerate-api.com/docs/free) (real-time exchange rates, no API key required)

## Prerequisites

- Python 3.10+
- PostgreSQL installed and running locally

## Installation

```bash
git clone https://github.com/AMENOUSSI/xof-exchange-pipeline.git
cd xof-exchange-pipeline

python -m venv venv
source venv/Scripts/activate   # Windows (Git Bash)
# or: venv\Scripts\activate    # Windows (PowerShell/CMD)
# or: source venv/bin/activate # Mac/Linux

pip install -r requirements.txt
```

## Configuration

Create a PostgreSQL database:

```sql
CREATE DATABASE xof_pipeline;
```

Create a `.env` file at the project root (excluded from version control, see `.gitignore`):

```
DB_HOST=localhost
DB_PORT=5432
DB_NAME=xof_pipeline
DB_USER=postgres
DB_PASSWORD=your_password
```

## Running the Pipeline

```bash
python pipeline.py
```

Each run:

1. Fetches current exchange rates from the API
2. Cleans and structures the data (calculates the XOF-equivalent rate for each currency)
3. Appends new rows to the `exchange_rates` table in PostgreSQL (historization, no overwrite)
4. Generates a summary chart of the latest rates

## Output

![XOF exchange rates chart](output/xof_rates_latest.png)

## Project Structure

```
xof-exchange-pipeline/
├── pipeline.py          # Main script (extract → transform → load → analyze)
├── requirements.txt     # Python dependencies
├── .env                 # PostgreSQL credentials (not committed)
├── .gitignore
├── output/
│   └── xof_rates_latest.png
└── README.md
```

## Roadmap

- Automated orchestration with Airflow (daily scheduled runs)
- Data quality tests with Great Expectations
- Interactive dashboard with Streamlit
- Containerization with Docker for easier deployment

---

Built by [Ablam Jules AMENOUSSI](https://github.com/AMENOUSSI)
