-- ============================================================================
-- cross_tool_validation.sql: 3-Way Revenue & KPI Benchmark Query
-- Filter Window: order_date BETWEEN DATE '2025-01-01' AND DATE '2026-06-30', Currency = USD
-- ============================================================================

USE CATALOG workspace;

USE SCHEMA ecom_poc;

-- COMMAND ----------

-- 1. Check parity across Gold tables over the benchmark date window (2025-01-01 to 2026-06-30)
SELECT
    'gold_daily_sales' AS gold_source,
    SUM(total_orders) AS total_orders,
    SUM(cancelled_orders) AS cancelled_orders,
    ROUND(
        SUM(cancelled_orders) * 100.0 / SUM(total_orders),
        2
    ) AS cancellation_rate_pct,
    SUM(net_revenue_usd) AS total_net_revenue_usd
FROM gold_daily_sales
WHERE
    order_date BETWEEN DATE '2025-01-01' AND DATE  '2026-06-30'
UNION ALL
SELECT
    'gold_revenue_breakdown' AS gold_source,
    SUM(total_orders) AS total_orders,
    SUM(cancelled_orders) AS cancelled_orders,
    ROUND(
        SUM(cancelled_orders) * 100.0 / SUM(total_orders),
        2
    ) AS cancellation_rate_pct,
    SUM(net_revenue_usd) AS total_net_revenue_usd
FROM gold_revenue_breakdown
WHERE
    order_date BETWEEN DATE '2025-01-01' AND DATE  '2026-06-30';

-- COMMAND ----------

-- 2. Overall Payment Success Rate Benchmark
SELECT
    SUM(total_txns) AS total_txns,
    SUM(success_txns) AS success_txns,
    ROUND(
        SUM(success_txns) * 100.0 / SUM(total_txns),
        2
    ) AS overall_payment_success_rate_pct
FROM gold_payment_success;