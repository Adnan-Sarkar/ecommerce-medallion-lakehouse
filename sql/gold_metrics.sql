-- ============================================================================
-- gold_metrics.sql: Canonical Gold Layer Metric Queries & Grain Verification
-- ============================================================================

USE CATALOG workspace;

USE SCHEMA ecom_poc;

-- COMMAND ----------

-- 1. Executive Headline KPIs (Full Dataset)
SELECT
    SUM(total_orders) AS total_orders,
    SUM(cancelled_orders) AS total_cancelled_orders,
    ROUND(
        SUM(cancelled_orders) * 100.0 / SUM(total_orders),
        2
    ) AS overall_cancellation_rate_pct,
    SUM(gross_revenue_usd) AS total_gross_revenue_usd,
    SUM(refunded_amount_usd) AS total_refunded_usd,
    SUM(net_revenue_usd) AS total_net_revenue_usd
FROM gold_daily_sales;

-- COMMAND ----------

-- 2. Revenue Breakdown by Category & Country (Top 15 Combinations)
SELECT
    category,
    country,
    SUM(total_orders) AS total_orders,
    SUM(total_units_sold) AS total_units_sold,
    SUM(net_revenue_usd) AS net_revenue_usd
FROM gold_revenue_breakdown
GROUP BY
    category,
    country
ORDER BY net_revenue_usd DESC
LIMIT 15;

-- COMMAND ----------

-- 3. Payment Method Success Performance
SELECT
    payment_method,
    total_txns,
    success_txns,
    failed_txns,
    pending_txns,
    refunded_txns,
    ROUND(
        payment_success_rate * 100.0,
        2
    ) AS success_rate_pct,
    settled_usd_amount
FROM gold_payment_success
ORDER BY total_txns DESC;

-- COMMAND ----------

-- 4. Top 10 Customers by Net USD Spend
SELECT * FROM gold_top_customers ORDER BY customer_rank ASC LIMIT 10;