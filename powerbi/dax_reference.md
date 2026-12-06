# PayPulse India — DAX Measures & Semantic Model Reference

This document catalogs the complete **Data Analysis Expressions (DAX)** measure library (`_Key_Measures`) and **What-If Numeric Range** parameter definitions powering the 3-page `PayPulse_Gateway_Dashboard.pbix` decision model.

---

## 1. Semantic Model & Star-Schema Relationships

All measures evaluate over the `fintech_core` star schema imported from PostgreSQL:

* **Fact Tables:**
  * `fact_transactions` (**6,461 rows** — transaction-level attempts, settlement status, GMV, MDR, bank interchange cost, and latency)
  * `fact_chargebacks` (**214 rows** — disputed transactions, chargeback amounts, and resolution status)
* **Dimension Tables (1-to-Many Single-Direction Filters):**
  * `dim_merchants[merchant_id]` $\rightarrow$ `fact_transactions[merchant_id]` & `fact_chargebacks[merchant_id]`
  * `dim_acquiring_rails[rail_key]` $\rightarrow$ `fact_transactions[rail_key]`
  * `dim_date[date_key]` $\rightarrow$ `fact_transactions[date_key]`

---

## 2. Page 1 Measures — Executive Gateway P&L & Unit Economics

### 1. Total Transaction Attempts
* **Format:** Whole Number (`#,##0`)
* **Purpose:** Counts total checkout payment attempts routed through the gateway.
```dax
Total Txn Attempts = COUNTROWS(fact_transactions)
```

### 2. Successful Transactions
* **Format:** Whole Number (`#,##0`)
* **Purpose:** Isolates settled transactions (`status = "SUCCESS"`).
```dax
Successful Txns = 
CALCULATE(
    COUNTROWS(fact_transactions),
    fact_transactions[status] = "SUCCESS"
)
```

### 3. Successful GMV (INR)
* **Format:** Currency (`₹#,##0.00`)
* **Purpose:** Total settled Gross Merchandise Value across all successful transactions (`INR 3,30,08,681.81`).
```dax
Successful GMV (INR) = 
CALCULATE(
    SUM(fact_transactions[gmv_inr]),
    fact_transactions[status] = "SUCCESS"
)
```

### 4. Gross MDR Revenue (INR)
* **Format:** Currency (`₹#,##0.00`)
* **Purpose:** Total Merchant Discount Rate fee billed to merchants on settled volume (`INR 5,88,261.12`).
```dax
Gross MDR Revenue (INR) = 
CALCULATE(
    SUM(fact_transactions[gross_mdr_inr]),
    fact_transactions[status] = "SUCCESS"
)
```

### 5. Bank Interchange Cost (INR)
* **Format:** Currency (`₹#,##0.00`)
* **Purpose:** Total acquiring bank and card-network pass-through fee incurred on settled volume (`INR 2,67,007.11`).
```dax
Bank Interchange Cost (INR) = 
CALCULATE(
    SUM(fact_transactions[bank_interchange_cost_inr]),
    fact_transactions[status] = "SUCCESS"
)
```

### 6. Net Gateway Margin (INR)
* **Format:** Currency (`₹#,##0.00`)
* **Purpose:** Core bottom-line variable profit retained after bank interchange (`INR 3,21,254.01`).
```dax
Net Gateway Margin (INR) = [Gross MDR Revenue (INR)] - [Bank Interchange Cost (INR)]
```

### 7. Net Take-Rate (bps)
* **Format:** Decimal Number (`0.0`)
* **Purpose:** Blended net yield expressed in basis points (`97.3 bps` = `0.973%` of Successful GMV).
```dax
Net Take-Rate (bps) = 
DIVIDE([Net Gateway Margin (INR)], [Successful GMV (INR)], 0) * 10000
```

### 8. Negative Margin Leakage (INR)
* **Format:** Currency (`₹#,##0.00`)
* **Purpose:** Isolates sub-cost transactions where bank interchange exceeded contracted merchant MDR (`-INR 5,652.50` concentrated in Enterprise Credit Cards).
```dax
Negative Margin Leakage (INR) = 
CALCULATE(
    SUMX(
        fact_transactions,
        fact_transactions[gross_mdr_inr] - fact_transactions[bank_interchange_cost_inr]
    ),
    fact_transactions[status] = "SUCCESS",
    fact_transactions[gross_mdr_inr] < fact_transactions[bank_interchange_cost_inr]
)
```

---

## 3. Page 2 Measures — Acquiring Bank SLA, Peak Congestion & Risk

### 9. Payment Success Rate %
* **Format:** Percentage (`0.0%`)
* **Purpose:** Overall authorization conversion rate (`91.6%`).
```dax
Payment Success Rate % = 
DIVIDE([Successful Txns], [Total Txn Attempts], 0)
```

### 10. Payment Failure Rate %
* **Format:** Percentage (`0.0%`)
* **Purpose:** Overall declined/timed-out transaction share (`8.4%`).
```dax
Payment Failure Rate % = 1 - [Payment Success Rate %]
```

### 11. Peak Failure Rate % (19–22h)
* **Format:** Percentage (`0.0%`)
* **Purpose:** Measures failure rate specifically during the `19:00–22:59` evening traffic surge (`12.3%` network average; `28.5%` on `SBI_PG` at 21:00).
```dax
Peak Failure Rate % (19-22h) = 
VAR PeakAttempts = 
    CALCULATE(
        [Total Txn Attempts],
        fact_transactions[is_peak_hour] = TRUE()
    )
VAR PeakFailures = 
    CALCULATE(
        [Total Txn Attempts],
        fact_transactions[is_peak_hour] = TRUE(),
        fact_transactions[status] <> "SUCCESS"
    )
RETURN
DIVIDE(PeakFailures, PeakAttempts, 0)
```

### 12. Avg Gateway Latency (ms)
* **Format:** Decimal Number (`0.0`)
* **Purpose:** Mean API round-trip response time after IQR winsorization at 4,200 ms (`1,530.5 ms` overall; `2,851 ms` peak on `SBI_PG`).
```dax
Avg Gateway Latency (ms) = AVERAGE(fact_transactions[gateway_latency_ms])
```

### 13. Chargeback Exposure (INR)
* **Format:** Currency (`₹#,##0.00`)
* **Purpose:** Total disputed transaction liability across active and lost chargebacks (`INR 3,52,399.15` total; `INR 2.18 L` in Travel).
```dax
Chargeback Exposure (INR) = 
CALCULATE(
    SUM(fact_chargebacks[dispute_amount_inr]),
    fact_chargebacks[dispute_status] IN {"OPEN", "LOST"}
)
```

---

## 4. Page 3 Measures & Parameters — What-If Routing & MDR Simulator

### What-If Parameter 1: `Traffic Shift %`
* **Purpose:** Models shifting 0% to 80% of leaky `AXIS_PG` and `SBI_PG` Credit Card GMV onto `HDFC_PG` (default `50%`).
```dax
Traffic Shift % = GENERATESERIES(0, 0.80, 0.05)

Traffic Shift % Value = SELECTEDVALUE('Traffic Shift %'[Traffic Shift %], 0.50)
```

### What-If Parameter 2: `MDR Uplift (bps)`
* **Purpose:** Models repricing contracted merchant floor MDR by 0 to +50 bps at renewal (default `+15 bps`).
```dax
MDR Uplift (bps) = GENERATESERIES(0, 50, 5)

MDR Uplift (bps) Value = SELECTEDVALUE('MDR Uplift (bps)'[MDR Uplift (bps)], 15)
```

### 14. Leakage Pool GMV (INR)
* **Format:** Currency (`₹#,##0`)
* **Purpose:** Isolates Credit Card GMV currently routed through high-cost acquiring partners (`AXIS_PG` and `SBI_PG`).
```dax
Leakage Pool GMV (INR) = 
CALCULATE(
    [Successful GMV (INR)],
    dim_acquiring_rails[payment_rail] = "Credit_Card",
    dim_acquiring_rails[acquiring_bank] IN {"AXIS_PG", "SBI_PG"}
)
```

### 15. Simulated Margin Recovery (INR)
* **Format:** Currency (`₹#,##0`)
* **Purpose:** Computes incremental profit generated from two levers: capturing `+45 bps` interchange spread on rerouted Credit Card GMV plus contracted MDR basis-point uplift across settled volume (`+INR 1,04,844` at benchmark settings).
```dax
Simulated Margin Recovery (INR) = 
VAR ShiftedGMV = [Leakage Pool GMV (INR)] * 'Traffic Shift %'[Traffic Shift % Value]
VAR RoutingSavings = ShiftedGMV * 0.0045
VAR MDRUpliftGain = [Successful GMV (INR)] * ('MDR Uplift (bps)'[MDR Uplift (bps) Value] / 10000)
RETURN
RoutingSavings + MDRUpliftGain
```

### 16. Projected Net Gateway Margin (INR)
* **Format:** Currency (`₹#,##0`)
* **Purpose:** Combines baseline realized margin with simulated recovery (`INR 4,26,099` total projected margin).
```dax
Projected Net Gateway Margin (INR) = [Net Gateway Margin (INR)] + [Simulated Margin Recovery (INR)]
```