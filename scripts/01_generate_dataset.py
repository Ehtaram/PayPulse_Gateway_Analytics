import os
import random
from datetime import datetime, timedelta
import numpy as np
import pandas as pd

# Fixed seed so every number stays consistent across Excel, Python, PostgreSQL, and Power BI
rng = np.random.default_rng(42)
random.seed(42)

os.makedirs("data", exist_ok=True)

BASE_RECORDS = 6460  # Plus 40 duplicate webhook retries = 6,500 raw rows

# 1. Merchant Catalog (180 mid-market & enterprise Indian merchants)
vertical_specs = {
    "EdTech": {"avg_ticket": 4200, "base_mdr": 0.0185, "base_cb": 0.008},
    "QuickCommerce": {"avg_ticket": 680, "base_mdr": 0.0140, "base_cb": 0.004},
    "Travel": {"avg_ticket": 7800, "base_mdr": 0.0175, "base_cb": 0.019},
    "Gaming": {"avg_ticket": 1150, "base_mdr": 0.0210, "base_cb": 0.024},
    "SaaS_B2B": {"avg_ticket": 9500, "base_mdr": 0.0195, "base_cb": 0.006},
}

cities = ["Bengaluru", "Mumbai", "Delhi NCR", "Hyderabad", "Pune", "Chennai"]
brand_stems = [
    "SkillForge", "CartSwift", "FlyEasy", "AceArena", "CloudDesk",
    "LearnGrid", "FreshBasket", "TripNest", "PlayPulse", "SyncFlow",
    "CodeVeda", "MetroMart", "StayRover", "WinVault", "StackMetrics",
    "EduSpark", "BlinkBox", "RailYatra", "LudoPrime", "BillCraft"
]

merchant_catalog = []
vertical_names = list(vertical_specs.keys())

for idx in range(1, 181):
    vert = vertical_names[idx % len(vertical_names)]
    m_name = f"{brand_stems[idx % len(brand_stems)]}_{idx:03d}"
    m_city = cities[idx % len(cities)]
    m_tier = "Enterprise" if idx % 4 == 0 else ("Growth" if idx % 2 == 0 else "SMB")
    # Enterprise accounts get a 30 bps MDR discount, creating margin squeeze on costly banks
    contract_mdr = round(vertical_specs[vert]["base_mdr"] - (0.0030 if m_tier == "Enterprise" else 0.0), 4)

    merchant_catalog.append({
        "merchant_id": f"MCH_{1000 + idx}",
        "merchant_name": m_name,
        "merchant_vertical": vert,
        "merchant_city": m_city,
        "merchant_tier": m_tier,
        "contracted_mdr_rate": contract_mdr,
    })

# 2. Payment Rails & Acquiring Bank Interchange Rates
rails = ["UPI", "Credit_Card", "Debit_Card", "NetBanking"]
rail_mix = [0.48, 0.27, 0.15, 0.10]

banks = ["HDFC_PG", "ICICI_PG", "AXIS_PG", "SBI_PG", "KOTAK_PG"]
bank_mix = [0.30, 0.26, 0.18, 0.16, 0.10]

bank_interchange_rates = {
    ("UPI", "HDFC_PG"): 0.0020, ("UPI", "ICICI_PG"): 0.0022, ("UPI", "AXIS_PG"): 0.0025,
    ("UPI", "SBI_PG"): 0.0018, ("UPI", "KOTAK_PG"): 0.0024,
    ("Credit_Card", "HDFC_PG"): 0.0155, ("Credit_Card", "ICICI_PG"): 0.0160,
    ("Credit_Card", "AXIS_PG"): 0.0192, ("Credit_Card", "SBI_PG"): 0.0188,
    ("Credit_Card", "KOTAK_PG"): 0.0170,
    ("Debit_Card", "HDFC_PG"): 0.0085, ("Debit_Card", "ICICI_PG"): 0.0088,
    ("Debit_Card", "AXIS_PG"): 0.0095, ("Debit_Card", "SBI_PG"): 0.0080, ("Debit_Card", "KOTAK_PG"): 0.0090,
    ("NetBanking", "HDFC_PG"): 0.0110, ("NetBanking", "ICICI_PG"): 0.0115,
    ("NetBanking", "AXIS_PG"): 0.0135, ("NetBanking", "SBI_PG"): 0.0125, ("NetBanking", "KOTAK_PG"): 0.0120,
}

decline_codes = [
    "BANK_GATEWAY_TIMEOUT", "INSUFFICIENT_FUNDS", "UPI_PIN_TIMEOUT",
    "ISSUER_DECLINE_RISK", "NETWORK_DROP_504"
]

# 3. Simulate 6,460 Gateway Transactions (Apr 1, 2026 - Sep 27, 2026)
window_start = datetime(2026, 4, 1, 0, 0, 0)
hourly_weights = np.array([
    0.01, 0.01, 0.01, 0.01, 0.01, 0.02, 0.03, 0.04, 0.05, 0.06, 0.06, 0.06,
    0.06, 0.05, 0.05, 0.05, 0.06, 0.06, 0.07, 0.08, 0.07, 0.05, 0.02, 0.01
])
hourly_weights = hourly_weights / hourly_weights.sum()

txn_rows = []
for seq in range(1, BASE_RECORDS + 1):
    merch = merchant_catalog[rng.integers(0, len(merchant_catalog))]
    vert = merch["merchant_vertical"]
    mean_ticket = vertical_specs[vert]["avg_ticket"]

    amount_inr = round(float(np.clip(rng.lognormal(mean=np.log(mean_ticket), sigma=0.55), 95.0, 85000.0)), 2)

    day_num = int(rng.integers(0, 180))
    hr = int(rng.choice(np.arange(24), p=hourly_weights))
    ts = window_start + timedelta(
        days=day_num,
        hours=hr,
        minutes=int(rng.integers(0, 60)),
        seconds=int(rng.integers(0, 60))
    )

    rail = str(rng.choice(rails, p=rail_mix))
    bank = str(rng.choice(banks, p=bank_mix))
    peak_evening = 19 <= hr <= 22

    # Peak evening congestion on AXIS_PG & SBI_PG drives failure spikes
    fail_prob = 0.075
    if bank in ("AXIS_PG", "SBI_PG") and peak_evening:
        fail_prob += 0.115
    elif bank == "KOTAK_PG" and rail == "UPI":
        fail_prob += 0.060

    status = "FAILED" if rng.random() < fail_prob else "SUCCESS"

    if status == "FAILED":
        latency = int(rng.integers(3200, 9500)) if bank in ("AXIS_PG", "SBI_PG") else int(rng.integers(1400, 4800))
        err_reason = str(rng.choice(decline_codes, p=[0.42, 0.22, 0.16, 0.12, 0.08]))
        mdr_collected = 0.00
        interchange_paid = 0.00
        settle_hrs = None
        cb_state = None
    else:
        latency = int(rng.integers(420, 1850)) if not peak_evening else int(rng.integers(650, 2900))
        err_reason = None
        mdr_collected = round(amount_inr * merch["contracted_mdr_rate"], 2)
        interchange_paid = round(amount_inr * bank_interchange_rates[(rail, bank)], 2)
        settle_hrs = 24 if bank in ("HDFC_PG", "ICICI_PG") else (48 if bank == "KOTAK_PG" else 72)

        cb_chance = vertical_specs[vert]["base_cb"] * (1.35 if rail == "Credit_Card" else 0.75)
        if rng.random() < cb_chance:
            cb_state = str(rng.choice(["DISPUTE_LOST", "DISPUTE_WON", "UNDER_REVIEW"], p=[0.52, 0.30, 0.18]))
        else:
            cb_state = None

    txn_rows.append({
        "transaction_id": f"TXN_{202600000 + seq}",
        "txn_timestamp": ts.strftime("%Y-%m-%d %H:%M:%S"),
        "merchant_id": merch["merchant_id"],
        "merchant_name": merch["merchant_name"],
        "merchant_vertical": merch["merchant_vertical"],
        "merchant_city": merch["merchant_city"],
        "merchant_tier": merch["merchant_tier"],
        "payment_rail": rail,
        "acquiring_bank": bank,
        "txn_amount_inr": amount_inr,
        "txn_status": status,
        "failure_reason": err_reason,
        "gateway_latency_ms": latency,
        "merchant_mdr_fee_inr": mdr_collected,
        "bank_interchange_cost_inr": interchange_paid,
        "settlement_tat_hours": settle_hrs,
        "chargeback_status": cb_state,
    })

gateway_df = pd.DataFrame(txn_rows)

# 4. Controlled Real-World Raw Flaws (to catch in Excel Audit & fix in Python ETL)
# Flaw A: 75 rows with messy lowercase/whitespace/missing '_PG' suffix in acquiring_bank
messy_bank_rows = rng.choice(gateway_df.index, size=75, replace=False)
gateway_df.loc[messy_bank_rows[:40], "acquiring_bank"] = (
    gateway_df.loc[messy_bank_rows[:40], "acquiring_bank"].str.lower() + " "
)
gateway_df.loc[messy_bank_rows[40:], "acquiring_bank"] = (
    "  " + gateway_df.loc[messy_bank_rows[40:], "acquiring_bank"].str.replace("_PG", "")
)

# Flaw B: 55 rows with NULL gateway_latency_ms (will impute via bank+rail median in Python)
null_latency_rows = rng.choice(gateway_df.index, size=55, replace=False)
gateway_df.loc[null_latency_rows, "gateway_latency_ms"] = np.nan

# Flaw C: 40 duplicate webhook retry records appended (brings total rows to 6,500)
webhook_dups = gateway_df.sample(n=40, random_state=42)
gateway_df = pd.concat([gateway_df, webhook_dups], ignore_index=True)

excel_file = os.path.join("data", "paypulse_raw_transactions.xlsx")
gateway_df.to_excel(excel_file, index=False, sheet_name="Raw_Gateway_Logs")

print(f"Saved: {excel_file}")
print(f"Rows: {len(gateway_df)} | Columns: {len(gateway_df.columns)}")