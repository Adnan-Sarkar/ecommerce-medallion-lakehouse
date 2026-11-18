-- Databricks notebook source
-- ============================================================================
-- 03_reconciliation.sql: Proof of Exact Row Accounting & Zero Bucket Overlap
-- ============================================================================

USE CATALOG workspace;

USE SCHEMA ecom_poc;

-- COMMAND ----------

-- 1. Executive Reconciliation Summary (Orders & Transactions)
SELECT
    'orders' AS dataset,
    (
        SELECT COUNT(*)
        FROM bronze_orders
    ) AS bronze_total,
    (
        SELECT COUNT(*)
        FROM silver_orders
    ) AS silver_accepted,
    (
        SELECT COUNT(*)
        FROM quarantine_orders
    ) AS quarantined,
    (
        SELECT COUNT(*)
        FROM dup_losers_orders
    ) AS duplicate_losers,
    (
        SELECT COUNT(*)
        FROM silver_orders
    ) + (
        SELECT COUNT(*)
        FROM quarantine_orders
    ) + (
        SELECT COUNT(*)
        FROM dup_losers_orders
    ) AS sum_of_outcomes,
    (
        SELECT COUNT(*)
        FROM bronze_orders
    ) - (
        (
            SELECT COUNT(*)
            FROM silver_orders
        ) + (
            SELECT COUNT(*)
            FROM quarantine_orders
        ) + (
            SELECT COUNT(*)
            FROM dup_losers_orders
        )
    ) AS variance_must_be_zero
UNION ALL
SELECT
    'transactions' AS dataset,
    (
        SELECT COUNT(*)
        FROM bronze_transactions
    ) AS bronze_total,
    (
        SELECT COUNT(*)
        FROM silver_transactions
    ) AS silver_accepted,
    (
        SELECT COUNT(*)
        FROM quarantine_transactions
    ) AS quarantined,
    (
        SELECT COUNT(*)
        FROM dup_losers_transactions
    ) AS duplicate_losers,
    (
        SELECT COUNT(*)
        FROM silver_transactions
    ) + (
        SELECT COUNT(*)
        FROM quarantine_transactions
    ) + (
        SELECT COUNT(*)
        FROM dup_losers_transactions
    ) AS sum_of_outcomes,
    (
        SELECT COUNT(*)
        FROM bronze_transactions
    ) - (
        (
            SELECT COUNT(*)
            FROM silver_transactions
        ) + (
            SELECT COUNT(*)
            FROM quarantine_transactions
        ) + (
            SELECT COUNT(*)
            FROM dup_losers_transactions
        )
    ) AS variance_must_be_zero;

-- COMMAND ----------

-- 2. Duplicate Breakdown: Exact Duplicate Rows vs. Duplicate Keys with Modified Payload
SELECT
    'orders' AS dataset,
    dup_type,
    COUNT(*) AS loser_count
FROM dup_losers_orders
GROUP BY
    dup_type
UNION ALL
SELECT
    'transactions' AS dataset,
    dup_type,
    COUNT(*) AS loser_count
FROM dup_losers_transactions
GROUP BY
    dup_type;

-- COMMAND ----------

-- 3. Example Winner vs. Loser Pairs for Orders
SELECT
    s.order_id,
    s._row_id AS winner_row_id,
    s.order_status AS winner_status,
    s.quantity AS winner_qty,
    d._row_id AS loser_row_id,
    d.order_status AS loser_status,
    d.quantity AS loser_qty,
    d.dup_type
FROM
    silver_orders s
    JOIN dup_losers_orders d USING (order_id)
LIMIT 10;

-- COMMAND ----------

-- 4. Zero-Overlap Verification (Returns 0 overlapping_rows for both datasets)
SELECT
    'orders_overlap' AS check_name,
    COUNT(*) AS overlapping_rows
FROM (
        SELECT _row_id
        FROM (
                SELECT _row_id
                FROM silver_orders
                UNION ALL
                SELECT _row_id
                FROM quarantine_orders
                UNION ALL
                SELECT _row_id
                FROM dup_losers_orders
            )
        GROUP BY
            _row_id
        HAVING
            COUNT(*) > 1
    )
UNION ALL
SELECT
    'txns_overlap' AS check_name,
    COUNT(*) AS overlapping_rows
FROM (
        SELECT _row_id
        FROM (
                SELECT _row_id
                FROM silver_transactions
                UNION ALL
                SELECT _row_id
                FROM quarantine_transactions
                UNION ALL
                SELECT _row_id
                FROM dup_losers_transactions
            )
        GROUP BY
            _row_id
        HAVING
            COUNT(*) > 1
    );