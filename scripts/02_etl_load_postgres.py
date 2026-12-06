import os
import numpy as np
import pandas as pd
from sqlalchemy import create_engine, text

# 1. PostgreSQL Connection Configuration (Update your local password here)
PG_USER = "postgres"
PG_PASSWORD = "1234"
PG_HOST = "localhost"
PG_PORT = "5432"
PG_DB = "paypulse_db"

engine = create_engine(  
    f"postgresql+psycopg2://{PG_USER}:{PG_PASSWORD}@{PG_HOST}:{PG_PORT}/{PG_DB}"
)

# 2. Extract Raw Excel Logs
raw_path = os.path.join("data", "paypulse_raw_transactions.xlsx")
df = pd.read_excel(raw_path, sheet_name="Raw_Gateway_Logs")
print(f"Loaded raw rows: {len(df)}")

# 3. Data Cleaning & Standardization
# A) Deduplicate retry webhooks on transaction_id
df = df.drop_duplicates(subset=["transaction_id"], keep="first").copy()
print(f"Rows after webhook deduplication: {len(df)}")

# B) Normalize acquiring_bank strings (strip whitespace, uppercase, ensure '_PG' suffix)
df["acquiring_bank"] = (
    df["acquiring_bank"]
    .astype(str)
    .str.strip()
    .str.upper()
    .apply(lambda val: val if val.endswith("_PG") else f"{val}_PG")
)

# C) Impute missing gateway_latency_ms using median per (payment_rail, acquiring_bank, txn_status)
group_medians = df.groupby(["payment_rail", "acquiring_bank", "txn_status"])["gateway_latency_ms"].transform("median")
df["gateway_latency_ms"] = df["gateway_latency_ms"].fillna(group_medians).round().astype(int)

# D) Standardize timestamps & derive temporal flags
df["txn_timestamp"] = pd.to_datetime(df["txn_timestamp"])
df["txn_date"] = df["txn_timestamp"].dt.date
df["txn_hour"] = df["txn_timestamp"].dt.hour.astype(int)
df["is_peak_hour"] = df["txn_hour"].between(19, 22)

# E) Engineer unit-economic margin columns
df["net_gateway_margin_inr"] = (df["merchant_mdr_fee_inr"] - df["bank_interchange_cost_inr"]).round(2)
df["is_negative_margin"] = (df["txn_status"] == "SUCCESS") & (df["net_gateway_margin_inr"] < 0)

# 4. Build Dimension & Fact DataFrames
# Dimension 1: dim_merchants
merchants_dim = (
    df[["merchant_id", "merchant_name", "merchant_vertical", "merchant_city", "merchant_tier"]]
    .drop_duplicates(subset=["merchant_id"])
    .sort_values("merchant_id")
    .copy()
)

# Recompute exact contracted MDR rate from successful transactions
succ_rates = (
    df[df["txn_status"] == "SUCCESS"]
    .assign(calc_rate=lambda x: (x["merchant_mdr_fee_inr"] / x["txn_amount_inr"]).round(4))
    .groupby("merchant_id")["calc_rate"]
    .median()
    .reset_index()
    .rename(columns={"calc_rate": "contracted_mdr_rate"})
)
merchants_dim = merchants_dim.merge(succ_rates, on="merchant_id", how="left")
merchants_dim["contracted_mdr_rate"] = merchants_dim["contracted_mdr_rate"].fillna(0.0175)

# Dimension 2: dim_acquiring_rails
interchange_lookup = {
    ("UPI", "HDFC_PG"): (0.0020, 24), ("UPI", "ICICI_PG"): (0.0022, 24), ("UPI", "AXIS_PG"): (0.0025, 72),
    ("UPI", "SBI_PG"): (0.0018, 72), ("UPI", "KOTAK_PG"): (0.0024, 48),
    ("Credit_Card", "HDFC_PG"): (0.0155, 24), ("Credit_Card", "ICICI_PG"): (0.0160, 24),
    ("Credit_Card", "AXIS_PG"): (0.0192, 72), ("Credit_Card", "SBI_PG"): (0.0188, 72),
    ("Credit_Card", "KOTAK_PG"): (0.0170, 48),
    ("Debit_Card", "HDFC_PG"): (0.0085, 24), ("Debit_Card", "ICICI_PG"): (0.0088, 24),
    ("Debit_Card", "AXIS_PG"): (0.0095, 72), ("Debit_Card", "SBI_PG"): (0.0080, 72),
    ("Debit_Card", "KOTAK_PG"): (0.0090, 48),
    ("NetBanking", "HDFC_PG"): (0.0110, 24), ("NetBanking", "ICICI_PG"): (0.0115, 24),
    ("NetBanking", "AXIS_PG"): (0.0135, 72), ("NetBanking", "SBI_PG"): (0.0125, 72),
    ("NetBanking", "KOTAK_PG"): (0.0120, 48),
}

rails_rows = [
    {
        "payment_rail": rail,
        "acquiring_bank": bank,
        "interchange_rate": rate,
        "sla_settlement_hrs": sla,
    }
    for (rail, bank), (rate, sla) in interchange_lookup.items()
]
rails_dim = pd.DataFrame(rails_rows)

# 5. Load Dimension Tables First & Fetch Auto-Generated route_id Keys
with engine.begin() as conn:
    conn.execute(text("TRUNCATE TABLE fintech_core.fact_chargebacks, fintech_core.fact_transactions, fintech_core.dim_acquiring_rails, fintech_core.dim_merchants RESTART IDENTITY CASCADE;"))

merchants_dim.to_sql("dim_merchants", engine, schema="fintech_core", if_exists="append", index=False)
rails_dim.to_sql("dim_acquiring_rails", engine, schema="fintech_core", if_exists="append", index=False)

route_map_df = pd.read_sql("SELECT route_id, payment_rail, acquiring_bank FROM fintech_core.dim_acquiring_rails;", engine)
df = df.merge(route_map_df, on=["payment_rail", "acquiring_bank"], how="left")

# Fact 1: fact_transactions
fact_txn_cols = [
    "transaction_id", "txn_timestamp", "txn_date", "txn_hour", "is_peak_hour",
    "merchant_id", "route_id", "txn_amount_inr", "txn_status", "failure_reason",
    "gateway_latency_ms", "merchant_mdr_fee_inr", "bank_interchange_cost_inr",
    "net_gateway_margin_inr", "is_negative_margin", "settlement_tat_hours"
]
fact_txn_df = df[fact_txn_cols].copy()
fact_txn_df.to_sql("fact_transactions", engine, schema="fintech_core", if_exists="append", index=False, chunksize=1000)

# Fact 2: fact_chargebacks (Only rows where chargeback_status is present)
cb_df = df[df["chargeback_status"].notna()][["transaction_id", "merchant_id", "txn_amount_inr", "chargeback_status"]].copy()
cb_df = cb_df.rename(columns={"txn_amount_inr": "disputed_amount_inr"})
# Standard ₹500 non-refundable dispute handling fee when dispute is lost
cb_df["dispute_penalty_inr"] = np.where(cb_df["chargeback_status"] == "DISPUTE_LOST", 500.00, 0.00)
cb_df.to_sql("fact_chargebacks", engine, schema="fintech_core", if_exists="append", index=False)

# Save cleaned flat copy for fast notebook EDA verification
clean_csv_path = os.path.join("data", "paypulse_cleaned_transactions.csv")
df.to_csv(clean_csv_path, index=False)

print("\nPostgreSQL Star Schema Load Complete:")
print(f" - dim_merchants:       {len(merchants_dim)} rows")
print(f" - dim_acquiring_rails: {len(rails_dim)} rows")
print(f" - fact_transactions:   {len(fact_txn_df)} rows")
print(f" - fact_chargebacks:    {len(cb_df)} rows")