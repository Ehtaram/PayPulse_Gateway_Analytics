SET search_path TO fintech_core, fintech_analytics, public;

-- QUERY 1: Executive Take-Rate & Net-MDR P&L by Payment Rail (FILTER + NULLIF)
-- Business Question: Which payment rails drive volume vs. which bleed net margin?
WITH rail_metrics AS (
    SELECT
        r.payment_rail,
        COUNT(t.transaction_id) AS total_attempts,
        COUNT(t.transaction_id) FILTER (WHERE t.txn_status = 'SUCCESS') AS success_txns,
        COUNT(t.transaction_id) FILTER (WHERE t.txn_status = 'FAILED') AS failed_txns,
        COALESCE(SUM(t.txn_amount_inr) FILTER (WHERE t.txn_status = 'SUCCESS'), 0.00) AS successful_gmv_inr,
        COALESCE(SUM(t.merchant_mdr_fee_inr), 0.00) AS gross_mdr_inr,
        COALESCE(SUM(t.bank_interchange_cost_inr), 0.00) AS bank_cost_inr,
        COALESCE(SUM(t.net_gateway_margin_inr), 0.00) AS net_margin_inr,
        COUNT(t.transaction_id) FILTER (WHERE t.is_negative_margin IS TRUE) AS negative_margin_txns
    FROM fintech_core.fact_transactions t
    JOIN fintech_core.dim_acquiring_rails r ON t.route_id = r.route_id
    GROUP BY r.payment_rail
)
SELECT
    payment_rail,
    total_attempts,
    success_txns,
    ROUND((success_txns::NUMERIC / NULLIF(total_attempts, 0)) * 100, 2) AS success_rate_pct,
    successful_gmv_inr,
    gross_mdr_inr,
    bank_cost_inr,
    net_margin_inr,
    -- Net Take-Rate in Basis Points (1% = 100 bps)
    ROUND((net_margin_inr / NULLIF(successful_gmv_inr, 0)) * 10000, 1) AS net_take_rate_bps,
    negative_margin_txns
FROM rail_metrics
ORDER BY net_margin_inr DESC;


-- QUERY 2: Negative-Margin Routing Audit (Acquiring Bank x Merchant Tier)
-- Business Question: Exact bank & merchant-tier pairs where Bank Cost > MDR Fee
SELECT
    r.payment_rail,
    r.acquiring_bank,
    m.merchant_tier,
    COUNT(t.transaction_id) AS successful_txns,
    ROUND(AVG(m.contracted_mdr_rate) * 100, 3) AS avg_mdr_pct,
    ROUND(AVG(r.interchange_rate) * 100, 3) AS bank_cost_pct,
    SUM(t.txn_amount_inr) AS gmv_inr,
    SUM(t.net_gateway_margin_inr) AS total_net_margin_inr,
    SUM(t.net_gateway_margin_inr) FILTER (WHERE t.is_negative_margin IS TRUE) AS direct_rupee_leakage_inr
FROM fintech_core.fact_transactions t
JOIN fintech_core.dim_acquiring_rails r ON t.route_id = r.route_id
JOIN fintech_core.dim_merchants m ON t.merchant_id = m.merchant_id
WHERE t.txn_status = 'SUCCESS'
GROUP BY r.payment_rail, r.acquiring_bank, m.merchant_tier
HAVING SUM(t.net_gateway_margin_inr) < 0
ORDER BY total_net_margin_inr ASC;


-- QUERY 3: Peak vs. Off-Peak Acquiring Bank SLA & Latency Degradation
-- Business Question: How severely do evening hours (19:00-22:59) degrade bank SLAs?
WITH bank_window_stats AS (
    SELECT
        r.acquiring_bank,
        CASE WHEN t.is_peak_hour THEN 'Peak (19:00-22:59)' ELSE 'Off-Peak' END AS traffic_window,
        COUNT(*) AS total_txns,
        COUNT(*) FILTER (WHERE t.txn_status = 'FAILED') AS failed_txns,
        ROUND(AVG(t.gateway_latency_ms), 0) AS avg_latency_ms,
        PERCENTILE_CONT(0.95) WITHIN GROUP (ORDER BY t.gateway_latency_ms)::INT AS p95_latency_ms,
        COALESCE(SUM(t.txn_amount_inr) FILTER (WHERE t.txn_status = 'FAILED'), 0.00) AS dropped_gmv_inr
    FROM fintech_core.fact_transactions t
    JOIN fintech_core.dim_acquiring_rails r ON t.route_id = r.route_id
    GROUP BY r.acquiring_bank, t.is_peak_hour
)
SELECT
    acquiring_bank,
    traffic_window,
    total_txns,
    failed_txns,
    ROUND((failed_txns::NUMERIC / NULLIF(total_txns, 0)) * 100, 2) AS failure_rate_pct,
    avg_latency_ms,
    p95_latency_ms,
    dropped_gmv_inr
FROM bank_window_stats
ORDER BY acquiring_bank, traffic_window DESC;


-- QUERY 4: Month-over-Month GMV, Margin Growth & Running Cumulative P&L (LAG + Window)
-- Business Question: Track monthly net margin trajectory and MoM basis-point drift
WITH monthly_ledger AS (
    SELECT
        DATE_TRUNC('month', t.txn_date)::DATE AS ledger_month,
        COUNT(*) FILTER (WHERE t.txn_status = 'SUCCESS') AS success_txns,
        SUM(t.txn_amount_inr) FILTER (WHERE t.txn_status = 'SUCCESS') AS monthly_gmv_inr,
        SUM(t.net_gateway_margin_inr) AS monthly_net_margin_inr
    FROM fintech_core.fact_transactions t
    GROUP BY DATE_TRUNC('month', t.txn_date)
)
SELECT
    ledger_month,
    success_txns,
    monthly_gmv_inr,
    monthly_net_margin_inr,
    LAG(monthly_net_margin_inr) OVER (ORDER BY ledger_month) AS prev_month_margin_inr,
    ROUND(
        ((monthly_net_margin_inr - LAG(monthly_net_margin_inr) OVER (ORDER BY ledger_month))
        / NULLIF(LAG(monthly_net_margin_inr) OVER (ORDER BY ledger_month), 0)) * 100,
        2
    ) AS mom_margin_growth_pct,
    SUM(monthly_net_margin_inr) OVER (
        ORDER BY ledger_month
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS cumulative_net_margin_inr
FROM monthly_ledger
ORDER BY ledger_month;


-- QUERY 5: Top 3 Highest-Risk Merchants per Vertical by Chargeback Exposure (DENSE_RANK)
-- Business Question: Which specific merchants require immediate T+3 reserve holds?
WITH merchant_risk AS (
    SELECT
        m.merchant_vertical,
        m.merchant_id,
        m.merchant_name,
        m.merchant_tier,
        COUNT(t.transaction_id) FILTER (WHERE t.txn_status = 'SUCCESS') AS valid_txns,
        COALESCE(SUM(t.txn_amount_inr) FILTER (WHERE t.txn_status = 'SUCCESS'), 0.00) AS total_gmv_inr,
        COUNT(cb.chargeback_id) AS dispute_count,
        COALESCE(SUM(cb.disputed_amount_inr), 0.00) AS disputed_gmv_inr,
        COALESCE(SUM(cb.dispute_penalty_inr), 0.00) AS penalty_loss_inr
    FROM fintech_core.dim_merchants m
    LEFT JOIN fintech_core.fact_transactions t ON m.merchant_id = t.merchant_id
    LEFT JOIN fintech_core.fact_chargebacks cb ON t.transaction_id = cb.transaction_id
    GROUP BY m.merchant_vertical, m.merchant_id, m.merchant_name, m.merchant_tier
),
ranked_merchants AS (
    SELECT
        *,
        ROUND((dispute_count::NUMERIC / NULLIF(valid_txns, 0)) * 100, 2) AS chargeback_rate_pct,
        DENSE_RANK() OVER (
            PARTITION BY merchant_vertical
            ORDER BY disputed_gmv_inr DESC, dispute_count DESC
        ) AS vertical_risk_rank
    FROM merchant_risk
    WHERE dispute_count > 0
)
SELECT
    merchant_vertical,
    vertical_risk_rank,
    merchant_id,
    merchant_name,
    merchant_tier,
    valid_txns,
    dispute_count,
    chargeback_rate_pct,
    disputed_gmv_inr,
    penalty_loss_inr
FROM ranked_merchants
WHERE vertical_risk_rank <= 3
ORDER BY merchant_vertical, vertical_risk_rank;


-- QUERY 6: Hierarchical Margin & Chargeback Rollup (GROUP BY ROLLUP + GROUPING)
-- Business Question: Single-pass executive summary by Vertical, Tier & Grand Total
SELECT
    COALESCE(m.merchant_vertical, 'ALL VERTICALS (GRAND TOTAL)') AS vertical,
    CASE
        WHEN GROUPING(m.merchant_tier) = 1 AND GROUPING(m.merchant_vertical) = 0 THEN 'VERTICAL SUBTOTAL'
        WHEN GROUPING(m.merchant_tier) = 1 AND GROUPING(m.merchant_vertical) = 1 THEN 'OVERALL TOTAL'
        ELSE m.merchant_tier
    END AS tier_level,
    COUNT(t.transaction_id) FILTER (WHERE t.txn_status = 'SUCCESS') AS success_txns,
    COALESCE(SUM(t.txn_amount_inr) FILTER (WHERE t.txn_status = 'SUCCESS'), 0.00) AS gmv_inr,
    COALESCE(SUM(t.net_gateway_margin_inr), 0.00) AS net_margin_inr,
    COALESCE(SUM(cb.disputed_amount_inr), 0.00) AS disputed_gmv_inr
FROM fintech_core.fact_transactions t
JOIN fintech_core.dim_merchants m ON t.merchant_id = m.merchant_id
LEFT JOIN fintech_core.fact_chargebacks cb ON t.transaction_id = cb.transaction_id
GROUP BY ROLLUP (m.merchant_vertical, m.merchant_tier)
ORDER BY m.merchant_vertical NULLS LAST, net_margin_inr DESC;


-- QUERY 7: Pre-Aggregated Materialized View for High-Speed Power BI Daily Trends
DROP MATERIALIZED VIEW IF EXISTS fintech_analytics.mv_daily_gateway_kpis;

CREATE MATERIALIZED VIEW fintech_analytics.mv_daily_gateway_kpis AS
SELECT
    t.txn_date,
    r.payment_rail,
    r.acquiring_bank,
    m.merchant_vertical,
    m.merchant_tier,
    t.is_peak_hour,
    COUNT(t.transaction_id) AS total_attempts,
    COUNT(t.transaction_id) FILTER (WHERE t.txn_status = 'SUCCESS') AS success_txns,
    COUNT(t.transaction_id) FILTER (WHERE t.txn_status = 'FAILED') AS failed_txns,
    ROUND(AVG(t.gateway_latency_ms), 1) AS avg_latency_ms,
    COALESCE(SUM(t.txn_amount_inr) FILTER (WHERE t.txn_status = 'SUCCESS'), 0.00) AS successful_gmv_inr,
    COALESCE(SUM(t.merchant_mdr_fee_inr), 0.00) AS gross_mdr_inr,
    COALESCE(SUM(t.bank_interchange_cost_inr), 0.00) AS bank_cost_inr,
    COALESCE(SUM(t.net_gateway_margin_inr), 0.00) AS net_margin_inr,
    COALESCE(SUM(cb.disputed_amount_inr), 0.00) AS disputed_gmv_inr,
    COALESCE(SUM(cb.dispute_penalty_inr), 0.00) AS dispute_penalty_inr
FROM fintech_core.fact_transactions t
JOIN fintech_core.dim_acquiring_rails r ON t.route_id = r.route_id
JOIN fintech_core.dim_merchants m ON t.merchant_id = m.merchant_id
LEFT JOIN fintech_core.fact_chargebacks cb ON t.transaction_id = cb.transaction_id
GROUP BY
    t.txn_date, r.payment_rail, r.acquiring_bank,
    m.merchant_vertical, m.merchant_tier, t.is_peak_hour
WITH DATA;

CREATE INDEX idx_mv_daily_kpis_date ON fintech_analytics.mv_daily_gateway_kpis (txn_date);