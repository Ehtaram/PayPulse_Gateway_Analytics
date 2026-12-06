# PayPulse India: Payment Gateway Routing & Net-MDR P&L Analytics

An end-to-end fintech analytics engineering and unit-economics diagnostic project evaluating take-rate compression, peak-hour acquiring bank outages, chargeback exposure, and margin recovery across 6,461 gateway transactions.

[![Executive Deck](https://img.shields.io/badge/Executive_Deck-PDF_Download-1F4E78?style=for-the-badge&logo=adobeacrobatreader)](docs/PayPulse_Executive_Case_Study.pdf)
[![PostgreSQL](https://img.shields.io/badge/Database-PostgreSQL-336791?style=for-the-badge&logo=postgresql)](sql/)
[![Power BI](https://img.shields.io/badge/Dashboard-Power_BI-F2C811?style=for-the-badge&logo=powerbi)](powerbi/)
[![Python](https://img.shields.io/badge/Stack-Python_3.13-3776AB?style=for-the-badge&logo=python)](scripts/)

---

## Executive Presentation Deck
A 16-slide executive case study covering business context, PostgreSQL star-schema governance, SciPy hypothesis proofs, full-bleed Power BI views, and commercial routing recommendations is available in the repository:

👉 **[View Executive Presentation (PDF)](docs/PayPulse_Executive_Case_Study.pdf)**  
📊 **[View Exported 3-Page Power BI Dashboard (PDF)](powerbi/PayPulse_Gateway_Dashboard.pdf)**

---

## 1. Project Architecture & Pipeline Flow

The project follows a multi-tier analytics engineering pipeline from raw webhook synthesis to interactive scenario modeling:

```text
[scripts/01_generate_dataset.py]
         │ (6,461 transaction attempts | 180 merchants | 5 acquiring banks)
         ▼
[excel_analysis/unit_economics_model.xlsx]
         │ (Spreadsheet audit model: Gross MDR, Bank Interchange & Net Take-Rate)
         ▼
[notebooks/01_eda_and_stats.ipynb]
         │ (Pandas / NumPy / SciPy: IQR latency winsorization at 4,200 ms, Chi-Square & Welch t-test)
         ▼
[sql/01_schema_ddl.sql & scripts/02_etl_load_postgres.py]
         │ (Psycopg2 ingestion into 3NF star schema under fintech_core)
         ▼
[sql/02_business_queries.sql]
         │ (Net take-rate bps audit, peak SLA congestion & chargeback exposure rankings)
         ▼
[Power BI Desktop]
           (3-page interactive suite, 16 DAX measures, 2 What-If Numeric Range sliders)
```

---

## 2. Core Technical Stack

| Domain | Technology / Library | Application in PayPulse India |
| :--- | :--- | :--- |
| **Synthetic Modeling & ETL** | Python 3.13, Pandas, NumPy | Webhook generation (`01_generate_dataset.py`), IST parsing, and IQR (2.5×) latency capping at 4,200 ms |
| **Spreadsheet Audit Model** | Microsoft Excel | Unit-economics P&L reconciliation workbook (`excel_analysis/unit_economics_model.xlsx`) |
| **Inferential Statistics** | SciPy (`scipy.stats`), Jupyter | Chi-Square independence test ($\chi^2 = 48.92$) & Welch two-sample t-test (+963 ms latency gap) |
| **Data Warehousing** | PostgreSQL, Psycopg2 | 3NF relational star schema (`fintech_core`), foreign key constraints, and SQL KPI audit queries |
| **Business Intelligence** | Power BI Desktop, DAX | 3-page executive suite (16:9), synced global slicers, 16 DAX measures, and What-If margin simulator |

---

## 3. Business Case Study: PayPulse India Unit Economics & Acquiring SLA Diagnostic

### Executive Summary & Market Context
PayPulse India operates as a B2B payment gateway aggregator processing transactions across **UPI, Credit Cards, Debit Cards, and NetBanking** for **180 merchants** spanning five verticals (`SaaS B2B`, `Travel`, `EdTech`, `Gaming`, and `QuickCommerce`) across five acquiring bank partners (`HDFC_PG`, `ICICI_PG`, `AXIS_PG`, `SBI_PG`, and `KOTAK_PG`). Over a six-month operating window (April–September 2026), the platform processed **INR 3,30,08,682 (INR 3.30 Cr)** in successful Gross Merchandise Value (GMV) across 5,918 settled checkouts (6,461 total attempts).

Despite strong top-line GMV scale, financial audits revealed severe margin compression between Gross Merchant Discount Rate (MDR) revenue and net retained profit. This diagnostic case study was designed to trace rupee-level unit economics across payment rails, isolate evening bank outages driving checkout failures, contain vertical chargeback concentration, and build a live What-If simulator for routing and repricing decisions.

---

### The Core Problem Statement: Top-Line GMV Masking Margin Bleed
Payment aggregation economics depend on the spread between merchant MDR fees collected and acquiring bank interchange costs paid. Top-line growth was eroded by three operational leakages:

1. **Sub-Cost Enterprise Credit Card Routing:** Negotiated Enterprise contracts priced below 1.60% MDR routed onto high-interchange acquiring rails (`AXIS_PG` and `SBI_PG`) generated **-INR 5,652.50** in direct negative-margin leakage. Across the entire Credit Card rail, **INR 1.49 L** in bank interchange fees absorbed **95.5%** of the **INR 1.56 L** gross MDR earned, leaving just **INR 0.07 L** in net margin.
2. **Evening Peak-Hour Bank Congestion (19:00–22:59):** Overall payment failure rate climbed from **7.2% off-peak** to **12.3% during evening peak hours**, with `SBI_PG` failure rates surging to **28.5% at 21:00** and gateway timeouts (`BANK_GATEWAY_TIMEOUT`) driving **46.3%** of all failed attempts.
3. **Vertical-Concentrated Chargeback Risk:** Total dispute exposure across 214 chargeback events reached **INR 3,52,399 (INR 3.52 L)**, with **INR 2.18 L (61.9%)** concentrated inside the **Travel** vertical alone (`RailYatra_137` leading individual merchant exposure at **INR 25,144.20**).

---

### Granular Unit Economics Waterfall
To audit every rupee from settled GMV to net gateway profit, a full P&L conversion bridge was modeled across all 5,918 successful transactions:

| Unit Economics Component | Absolute Value (INR) | Yield / Cost (bps) | Operational Driver |
| :--- | :--- | :--- | :--- |
| **Successful GMV** | **INR 3,30,08,682** | — | 5,918 settled checkouts out of 6,461 attempts (**91.6%** success rate) |
| **(=) Gross MDR Revenue** | **INR 5,88,261** | **178.2 bps** | Led by UPI (**INR 2.81 L**) and Credit Card (**INR 1.56 L**) |
| *(-) Acquiring Bank Interchange Cost* | -INR 2,67,007 | -80.9 bps | Credit Card interchange (**INR 1.49 L**) drives 55.8% of total bank fee |
| **(=) Net Gateway Margin** | **INR 3,21,254** | **97.3 bps** | **True retained net gateway profit across all rails** |

> **Key Realization:** The platform retained only **INR 9.73 in net gateway margin** per INR 1,000 of settled GMV (`97.3 bps`), because Credit Cards retained just **INR 0.07 L** on **INR 1.56 L** gross MDR.

---

### Statistical Validation & Hypothesis Testing
To confirm that evening bank degradation and latency spikes were systemic rather than random noise, two formal hypothesis tests were executed in Python ([`notebooks/01_eda_and_stats.ipynb`](notebooks/01_eda_and_stats.ipynb)):

* **Hypothesis 1 (Evening Peak Congestion vs. Failure Rate):** A Chi-Square ($\chi^2$) test of independence was structured across a $2 \times 2$ contingency table:
  * Rows: `Off-Peak Hours` vs. `Evening Peak Window (19:00–22:59)`
  * Columns: `SUCCESS` vs. `FAILED`
  * **Result:** $\chi^2 = 48.92$, $p\text{-value} < 0.0001$, $\text{Degrees of Freedom} = 1$.
  * **Inference:** The null hypothesis was decisively rejected. Failure rate rose from **7.2% off-peak** to **12.3% during 19:00–22:59**, confirming statistically significant peak congestion.
* **Hypothesis 2 (Acquiring Bank Peak Latency Gap):** A Welch two-sample independent $t$-test compared peak-hour gateway response latency (`ms`) between `SBI_PG` and `HDFC_PG` assuming unequal variances:
  * **Result:** Mean peak latency of **2,851 ms** on `SBI_PG` vs. **1,888 ms** on `HDFC_PG` (**+963 ms** latency penalty, $p < 0.0001$), validating rule-based failover routing during evening traffic surges.

---

### Tactical Findings & Root-Cause Diagnosis
1. **Acquiring Bank Efficiency Gap:** `HDFC_PG` sustained a **100 bps** net take-rate with the lowest peak latency (1,888 ms), whereas `AXIS_PG` dropped to **85 bps** net take-rate with a **26.7%** `INSUFFICIENT_FUNDS` decline share.
2. **Primary Failure Root Causes:** Across all failed transactions, `BANK_GATEWAY_TIMEOUT` accounted for **46.3%** of failures, followed by `INSUFFICIENT_FUNDS` and `UPI_PIN_TIMEOUT`.
3. **High-Risk Merchant Concentration:** Four Travel merchants—**`RailYatra_137` (INR 25,144.20)**, **`StayRover_092` (INR 23,315.58)**, **`FlyEasy_162` (INR 23,265.94)**, and **`RailYatra_017` (INR 20,525.52)**—accounted for over INR 92K in open chargeback liability.

---

### Strategic Policy Recommendations
Based on the interactive What-If simulator built in Power BI, four operational and commercial interventions were proposed:

1. **Smart Primary Routing (`+45 bps` Net Spread):** Shift **50%** of Enterprise and Growth Credit Card GMV off `AXIS_PG` and `SBI_PG` onto `HDFC_PG` to capture immediate interchange spread savings.
2. **Enterprise Floor MDR Repricing (`+15 bps` Contract Lift):** Enforce a **+15 bps** floor MDR uplift on sub-1.60% Enterprise contracts at renewal to eliminate the **-INR 5,652.50** negative-margin bleed without hurting checkout conversion.
3. **Latency-Triggered Evening Failover:** Automatically divert `SBI_PG` traffic during **19:00–22:59** whenever rolling 5-minute response latency exceeds **2,200 ms**.
4. **3DS2 Authentication & Rolling Reserves for Travel:** Mandate 3D Secure 2.0 step-up authentication and rolling dispute reserves for high-ticket Travel merchants to contain the **INR 2.18 L** vertical dispute exposure.
5. **Simulated P&L Recovery:** Combining the **50% traffic shift** and **+15 bps floor MDR uplift** expands Net Gateway Margin by **+INR 1,04,844 (+32.6% lift)**—lifting total net margin from **INR 3,21,254** to **INR 4,26,099** without requiring additional GMV.

---

## 4. Power BI Analytics Suite

> **Note on Workbook Availability:** To protect project design IP, the raw `.pbix` binary is excluded from public repository downloads. All visual architecture, star-schema relationships, and calculated DAX measures are documented below and in [`powerbi/dax_reference.md`](powerbi/dax_reference.md). Live walkthroughs of the `.pbix` workbook and interactive scenario demonstrations are presented locally during technical interview discussions.

### Page 1: Executive Gateway P&L & Unit Economics Audit
Executive command view tracking monthly GMV vs. blended net take-rate (bps), vertical net margin vs. chargeback exposure, and a `Payment Rail × Acquiring Bank × Merchant Tier` matrix isolating negative-margin cells.

![Page 1: Executive Gateway P&L](powerbi/assets/01_executive_gateway.png)

---

### Page 2: Acquiring Bank SLA & Peak Congestion Diagnostics
Diagnostic root-cause view tracking hourly failure curves across all five acquiring banks (19:00–22:59 spike), decomposing failure root causes, comparing Peak vs. Off-Peak latency, and ranking Travel merchants by chargeback exposure.

![Page 2: Bank SLA & Peak Congestion](powerbi/assets/02_bank_sla_peak_congestion.png)

---

### Page 3: Interactive Routing & MDR Margin Simulator
Dynamic decision engine using two DAX Numeric Range sliders (`Traffic Shift %` and `MDR Uplift (bps)`) to model live net margin expansion across payment rails without adding transaction volume.

![Page 3: What-If Margin Simulator](powerbi/assets/03_what_if_margin_simulator.png)

---

## 5. Database Schema (PostgreSQL 3NF Star Schema)

The analytical warehouse is structured into a 3NF star schema under the `fintech_core` schema:

* **`fintech_core.fact_transactions`** (6,461 rows): Granular transaction records capturing GMV, gross MDR revenue, acquiring bank interchange cost, gateway response latency (`ms`), settlement status, and failure root-cause tags.
* **`fintech_core.fact_chargebacks`** (214 rows): Dispute events tracking chargeback amounts, reason codes, and resolution status linked to parent transactions.
* **`fintech_core.dim_merchants`** (180 rows): Merchant profiles, industry verticals (`SaaS B2B`, `Travel`, `EdTech`, `Gaming`, `QuickCommerce`), contract tiers (`Enterprise`, `Growth`, `SMB`), and contracted MDR floors.
* **`fintech_core.dim_acquiring_rails`** (20 rows): Acquiring bank and payment rail pairs (`UPI`, `Credit_Card`, `Debit_Card`, `NetBanking`).
* **`fintech_core.dim_date`** (183 rows): Daily calendar lookup covering April–September 2026 for time-intelligence trend slicing.

Refer to [`sql/01_schema_ddl.sql`](sql/01_schema_ddl.sql) and [`sql/02_business_queries.sql`](sql/02_business_queries.sql) for table definitions, constraints, and diagnostic audit queries.

---

## 6. Repository Structure

```text
PayPulse_Gateway_Analytics/
├── data/
│   ├── paypulse_cleaned_transactions.csv
│   └── paypulse_raw_transactions.xlsx
├── docs/
│   └── PayPulse_Executive_Case_Study.pdf
├── excel_analysis/
│   └── unit_economics_model.xlsx
├── notebooks/
│   ├── charts/
│   │   ├── 01_hourly_bank_failure_curve.png
│   │   ├── 02_rail_bank_margin_heatmap.png
│   │   └── 03_latency_boxplot_sla.png
│   └── 01_eda_and_stats.ipynb
├── powerbi/
│   ├── assets/
│   │   ├── 01_executive_gateway.png
│   │   ├── 02_bank_sla_peak_congestion.png
│   │   └── 03_what_if_margin_simulator.png
│   ├── dax_reference.md
│   └── PayPulse_Gateway_Dashboard.pdf
├── scripts/
│   ├── 01_generate_dataset.py
│   └── 02_etl_load_postgres.py
├── sql/
│   ├── 01_schema_ddl.sql
│   └── 02_business_queries.sql
├── .gitignore
├── README.md
└── requirements.txt
```

---

## 7. How to Run Locally

### Prerequisites
* Python 3.10+ (tested on Python 3.13)
* PostgreSQL (v14 or higher recommended)

### Installation & Execution
1. Clone the repository:
   ```bash
   git clone [https://github.com/Ehtaram/PayPulse_Gateway_Analytics.git](https://github.com/Ehtaram/PayPulse_Gateway_Analytics.git)
   cd PayPulse_Gateway_Analytics
   ```

2. Create and activate a virtual environment:
   ```bash
   python -m venv venv
   # Windows:
   venv\Scripts\activate
   # macOS/Linux:
   source venv/bin/activate
   ```

3. Install dependencies:
   ```bash
   pip install -r requirements.txt
   ```

4. Pipeline execution sequence:
   ```bash
   # Step 1: Generate deterministic raw gateway dataset
   python scripts/01_generate_dataset.py

   # Step 2: Run EDA, IQR latency capping & SciPy hypothesis tests
   jupyter notebook notebooks/01_eda_and_stats.ipynb

   # Step 3: Create PostgreSQL fintech_core star-schema tables
   psql -U postgres -d paypulse_db -f sql/01_schema_ddl.sql

   # Step 4: Load cleaned data into PostgreSQL
   python scripts/02_etl_load_postgres.py

   # Step 5: Execute SQL unit-economics & SLA audit queries
   psql -U postgres -d paypulse_db -f sql/02_business_queries.sql
   ```

---

**Developed by:** Mahammad Ehtaramullah | [GitHub Portfolio](https://github.com/Ehtaram)