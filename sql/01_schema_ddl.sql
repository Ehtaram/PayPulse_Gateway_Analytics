-- 1. Create Logical Schemas
CREATE SCHEMA IF NOT EXISTS fintech_core;
CREATE SCHEMA IF NOT EXISTS fintech_analytics;

SET search_path TO fintech_core, public;

-- Drop existing objects in dependency order for clean re-runs
DROP VIEW IF EXISTS fintech_analytics.vw_gateway_executive_feed;
DROP TABLE IF EXISTS fintech_core.fact_chargebacks;
DROP TABLE IF EXISTS fintech_core.fact_transactions;
DROP TABLE IF EXISTS fintech_core.dim_acquiring_rails;
DROP TABLE IF EXISTS fintech_core.dim_merchants;

-- 2. DIMENSION TABLE 1: dim_merchants (180 B2B Merchants)
CREATE TABLE fintech_core.dim_merchants (
    merchant_id         VARCHAR(15) PRIMARY KEY,
    merchant_name       VARCHAR(100) NOT NULL,
    merchant_vertical   VARCHAR(40) NOT NULL,
    merchant_city       VARCHAR(40) NOT NULL,
    merchant_tier       VARCHAR(20) NOT NULL,
    contracted_mdr_rate NUMERIC(6, 4) NOT NULL,
    CONSTRAINT chk_merchant_tier CHECK (merchant_tier IN ('Enterprise', 'Growth', 'SMB')),
    CONSTRAINT chk_contracted_mdr CHECK (contracted_mdr_rate >= 0.0000 AND contracted_mdr_rate <= 0.1000)
);

-- 3. DIMENSION TABLE 2: dim_acquiring_rails (20 Payment Rail x Bank Routes)
CREATE TABLE fintech_core.dim_acquiring_rails (
    route_id            INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    payment_rail        VARCHAR(25) NOT NULL,
    acquiring_bank      VARCHAR(25) NOT NULL,
    interchange_rate    NUMERIC(6, 4) NOT NULL,
    sla_settlement_hrs  INT NOT NULL,
    CONSTRAINT uq_rail_bank UNIQUE (payment_rail, acquiring_bank),
    CONSTRAINT chk_rail_name CHECK (payment_rail IN ('UPI', 'Credit_Card', 'Debit_Card', 'NetBanking')),
    CONSTRAINT chk_bank_name CHECK (acquiring_bank IN ('HDFC_PG', 'ICICI_PG', 'AXIS_PG', 'SBI_PG', 'KOTAK_PG'))
);

-- 4. FACT TABLE 1: fact_transactions (6,460 Deduplicated Gateway Logs)
CREATE TABLE fintech_core.fact_transactions (
    transaction_id              VARCHAR(25) PRIMARY KEY,
    txn_timestamp               TIMESTAMPTZ NOT NULL,
    txn_date                    DATE NOT NULL,
    txn_hour                    SMALLINT NOT NULL,
    is_peak_hour                BOOLEAN NOT NULL,
    merchant_id                 VARCHAR(15) NOT NULL,
    route_id                    INT NOT NULL,
    txn_amount_inr              NUMERIC(12, 2) NOT NULL,
    txn_status                  VARCHAR(15) NOT NULL,
    failure_reason              VARCHAR(40),
    gateway_latency_ms          INT NOT NULL,
    merchant_mdr_fee_inr        NUMERIC(12, 2) NOT NULL DEFAULT 0.00,
    bank_interchange_cost_inr   NUMERIC(12, 2) NOT NULL DEFAULT 0.00,
    net_gateway_margin_inr      NUMERIC(12, 2) NOT NULL DEFAULT 0.00,
    is_negative_margin          BOOLEAN NOT NULL DEFAULT FALSE,
    settlement_tat_hours        INT,
    CONSTRAINT fk_txn_merchant FOREIGN KEY (merchant_id)
        REFERENCES fintech_core.dim_merchants (merchant_id) ON DELETE RESTRICT,
    CONSTRAINT fk_txn_route FOREIGN KEY (route_id)
        REFERENCES fintech_core.dim_acquiring_rails (route_id) ON DELETE RESTRICT,
    CONSTRAINT chk_txn_amount_pos CHECK (txn_amount_inr > 0.00),
    CONSTRAINT chk_txn_hour_bounds CHECK (txn_hour BETWEEN 0 AND 23),
    CONSTRAINT chk_txn_status_val CHECK (txn_status IN ('SUCCESS', 'FAILED')),
    CONSTRAINT chk_latency_pos CHECK (gateway_latency_ms > 0)
);

-- 5. FACT TABLE 2: fact_chargebacks (Dispute & Reserve Exposure Sub-Ledger)
CREATE TABLE fintech_core.fact_chargebacks (
    chargeback_id       INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    transaction_id      VARCHAR(25) NOT NULL UNIQUE,
    merchant_id         VARCHAR(15) NOT NULL,
    disputed_amount_inr NUMERIC(12, 2) NOT NULL,
    chargeback_status   VARCHAR(25) NOT NULL,
    dispute_penalty_inr NUMERIC(10, 2) NOT NULL DEFAULT 0.00,
    CONSTRAINT fk_cb_txn FOREIGN KEY (transaction_id)
        REFERENCES fintech_core.fact_transactions (transaction_id) ON DELETE RESTRICT,
    CONSTRAINT fk_cb_merchant FOREIGN KEY (merchant_id)
        REFERENCES fintech_core.dim_merchants (merchant_id) ON DELETE RESTRICT,
    CONSTRAINT chk_cb_status CHECK (chargeback_status IN ('DISPUTE_LOST', 'DISPUTE_WON', 'UNDER_REVIEW'))
);

-- 6. PERFORMANCE INDEXES (Including Partial Index for Failed Transactions)
CREATE INDEX idx_fact_txn_merchant ON fintech_core.fact_transactions (merchant_id);
CREATE INDEX idx_fact_txn_route ON fintech_core.fact_transactions (route_id);
CREATE INDEX idx_fact_txn_date ON fintech_core.fact_transactions (txn_date);
CREATE INDEX idx_fact_txn_failed_only ON fintech_core.fact_transactions (route_id, txn_hour)
    WHERE txn_status = 'FAILED';

-- 7. ANALYTICS VIEW FOR POWER BI DIRECT REPORTING
CREATE OR REPLACE VIEW fintech_analytics.vw_gateway_executive_feed AS
SELECT
    t.transaction_id,
    t.txn_timestamp,
    t.txn_date,
    t.txn_hour,
    t.is_peak_hour,
    m.merchant_id,
    m.merchant_name,
    m.merchant_vertical,
    m.merchant_city,
    m.merchant_tier,
    m.contracted_mdr_rate,
    r.route_id,
    r.payment_rail,
    r.acquiring_bank,
    r.interchange_rate,
    t.txn_amount_inr,
    t.txn_status,
    t.failure_reason,
    t.gateway_latency_ms,
    t.merchant_mdr_fee_inr,
    t.bank_interchange_cost_inr,
    t.net_gateway_margin_inr,
    t.is_negative_margin,
    t.settlement_tat_hours,
    cb.chargeback_status,
    COALESCE(cb.disputed_amount_inr, 0.00) AS disputed_amount_inr,
    COALESCE(cb.dispute_penalty_inr, 0.00) AS dispute_penalty_inr
FROM fintech_core.fact_transactions t
JOIN fintech_core.dim_merchants m ON t.merchant_id = m.merchant_id
JOIN fintech_core.dim_acquiring_rails r ON t.route_id = r.route_id
LEFT JOIN fintech_core.fact_chargebacks cb ON t.transaction_id = cb.transaction_id;