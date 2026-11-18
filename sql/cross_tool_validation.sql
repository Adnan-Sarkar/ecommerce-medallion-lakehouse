-- ============================================================================
-- cross_tool_validation.sql: 3-Way Revenue & KPI Benchmark Query
-- Filter Window: order_date BETWEEN DATE '2025-01-01' AND DATE '2026-06-30', Currency = USD
-- ============================================================================

USE CATALOG workspace;

USE SCHEMA ecom_poc;

SELECT
    '1. gold_daily_sales (2025-01-01 to 2026-06-30)' AS benchmark_source,
    SUM(total_orders) AS total_orders_or_txns,
    SUM(cancelled_orders) AS cancelled_or_success_count,
    ROUND(
        SUM(cancelled_orders) * 100.0 / SUM(total_orders),
        2
    ) AS rate_pct,
    SUM(net_revenue_usd) AS total_net_revenue_usd
FROM gold_daily_sales
WHERE
    order_date BETWEEN DATE '2025-01-01' AND DATE  '2026-06-30'
UNION ALL
SELECT
    '2. gold_revenue_breakdown (2025-01-01 to 2026-06-30)' AS benchmark_source,
    SUM(total_orders) AS total_orders_or_txns,
    SUM(cancelled_orders) AS cancelled_or_success_count,
    ROUND(
        SUM(cancelled_orders) * 100.0 / SUM(total_orders),
        2
    ) AS rate_pct,
    SUM(net_revenue_usd) AS total_net_revenue_usd
FROM gold_revenue_breakdown
WHERE
    order_date BETWEEN DATE '2025-01-01' AND DATE  '2026-06-30'
UNION ALL
SELECT
    '3. gold_payment_success (All Validated Transactions)' AS benchmark_source,
    SUM(total_txns) AS total_orders_or_txns,
    SUM(success_txns) AS cancelled_or_success_count,
    ROUND(
        SUM(success_txns) * 100.0 / SUM(total_txns),
        2
    ) AS rate_pct,
    SUM(settled_usd_amount) AS total_net_revenue_usd
FROM gold_payment_success;