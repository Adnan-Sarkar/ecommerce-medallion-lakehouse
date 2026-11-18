-- Databricks notebook source
-- ============================================================================
-- 04_gold.sql: Business-Ready Gold Marts with Explicit Grain & Documentation
-- ============================================================================

USE CATALOG workspace;

USE SCHEMA ecom_poc;

-- COMMAND ----------

-- Intermediate Order-Grain Payment Aggregation (Prevents Many-to-One Join Fan-Out)
CREATE
OR
REPLACE
    TEMP VIEW v_order_payment_agg AS
SELECT
    order_id,
    COUNT(txn_id) AS total_txns_for_order,
    COUNT(
        CASE
            WHEN txn_status = 'SUCCESS' THEN 1
        END
    ) AS success_txns_for_order,
    COALESCE(
        SUM(
            CASE
                WHEN currency = 'USD'
                AND txn_status = 'SUCCESS' THEN amount
                ELSE 0
            END
        ),
        0
    ) AS gross_usd,
    COALESCE(
        SUM(
            CASE
                WHEN currency = 'USD'
                AND txn_status = 'REFUNDED' THEN amount
                ELSE 0
            END
        ),
        0
    ) AS refunded_usd,
    COALESCE(
        SUM(
            CASE
                WHEN currency = 'USD'
                AND txn_status = 'SUCCESS' THEN amount
                ELSE 0
            END
        ),
        0
    ) - COALESCE(
        SUM(
            CASE
                WHEN currency = 'USD'
                AND txn_status = 'REFUNDED' THEN amount
                ELSE 0
            END
        ),
        0
    ) AS net_settled_usd,
    COALESCE(
        SUM(
            CASE
                WHEN currency = 'EUR'
                AND txn_status = 'SUCCESS' THEN amount
                ELSE 0
            END
        ),
        0
    ) - COALESCE(
        SUM(
            CASE
                WHEN currency = 'EUR'
                AND txn_status = 'REFUNDED' THEN amount
                ELSE 0
            END
        ),
        0
    ) AS net_settled_eur,
    COALESCE(
        SUM(
            CASE
                WHEN currency = 'GBP'
                AND txn_status = 'SUCCESS' THEN amount
                ELSE 0
            END
        ),
        0
    ) - COALESCE(
        SUM(
            CASE
                WHEN currency = 'GBP'
                AND txn_status = 'REFUNDED' THEN amount
                ELSE 0
            END
        ),
        0
    ) AS net_settled_gbp
FROM silver_transactions
GROUP BY
    order_id;

-- COMMAND ----------

CREATE
OR
REPLACE
    TEMP VIEW v_order_enriched AS
SELECT
    o.order_id,
    o.customer_id,
    o.order_date,
    o.category,
    o.country,
    o.quantity,
    o.unit_price,
    o.order_line_total,
    o.order_status,
    COALESCE(p.total_txns_for_order, 0) AS total_txns_for_order,
    COALESCE(p.success_txns_for_order, 0) AS success_txns_for_order,
    CASE
        WHEN o.order_status <> 'CANCELLED' THEN COALESCE(p.gross_usd, 0.00)
        ELSE 0.00
    END AS gross_revenue_usd,
    CASE
        WHEN o.order_status <> 'CANCELLED' THEN COALESCE(p.refunded_usd, 0.00)
        ELSE 0.00
    END AS refunded_amount_usd,
    CASE
        WHEN o.order_status <> 'CANCELLED' THEN COALESCE(p.net_settled_usd, 0.00)
        ELSE 0.00
    END AS net_revenue_usd,
    CASE
        WHEN o.order_status <> 'CANCELLED' THEN COALESCE(p.net_settled_eur, 0.00)
        ELSE 0.00
    END AS net_settled_eur,
    CASE
        WHEN o.order_status <> 'CANCELLED' THEN COALESCE(p.net_settled_gbp, 0.00)
        ELSE 0.00
    END AS net_settled_gbp
FROM
    silver_orders o
    LEFT JOIN v_order_payment_agg p USING (order_id);

-- COMMAND ----------

-- ----------------------------------------------------------------------------
-- GOLD MART 1: gold_daily_sales
-- Grain: 1 row per order_date | Unique Key: order_date
-- ----------------------------------------------------------------------------
CREATE
OR
REPLACE
TABLE gold_daily_sales (
    order_date DATE COMMENT 'Calendar date the order was placed (Unique Key, 1 row per date)',
    total_orders BIGINT COMMENT 'Count of distinct validated orders placed on order_date',
    cancelled_orders BIGINT COMMENT 'Count of validated orders on order_date with order_status = CANCELLED',
    delivered_orders BIGINT COMMENT 'Count of validated orders on order_date with order_status = DELIVERED',
    cancellation_rate DECIMAL(6, 4) COMMENT 'Ratio of cancelled_orders / total_orders (0.0000 to 1.0000)',
    gross_revenue_usd DECIMAL(16, 2) COMMENT 'Gross USD settled amount from SUCCESS transactions on non-cancelled orders',
    refunded_amount_usd DECIMAL(16, 2) COMMENT 'Total USD refunded amount from REFUNDED transactions on non-cancelled orders',
    net_revenue_usd DECIMAL(16, 2) COMMENT 'Canonical headline Net Revenue in USD (gross_revenue_usd - refunded_amount_usd for non-cancelled orders)'
) COMMENT 'Daily sales and cancellation rate mart (Grain: 1 row per order_date; Key: order_date)';

INSERT
    OVERWRITE gold_daily_sales
SELECT
    order_date,
    COUNT(order_id) AS total_orders,
    COUNT(
        CASE
            WHEN order_status = 'CANCELLED' THEN 1
        END
    ) AS cancelled_orders,
    COUNT(
        CASE
            WHEN order_status = 'DELIVERED' THEN 1
        END
    ) AS delivered_orders,
    CAST(
        COUNT(
            CASE
                WHEN order_status = 'CANCELLED' THEN 1
            END
        ) * 1.0 / COUNT(order_id) AS DECIMAL(6, 4)
    ) AS cancellation_rate,
    CAST(
        SUM(gross_revenue_usd) AS DECIMAL(16, 2)
    ) AS gross_revenue_usd,
    CAST(
        SUM(refunded_amount_usd) AS DECIMAL(16, 2)
    ) AS refunded_amount_usd,
    CAST(
        SUM(net_revenue_usd) AS DECIMAL(16, 2)
    ) AS net_revenue_usd
FROM v_order_enriched
GROUP BY
    order_date
ORDER BY order_date;

-- COMMAND ----------

-- ----------------------------------------------------------------------------
-- GOLD MART 2: gold_revenue_breakdown
-- Grain: 1 row per (order_date, category, country)
-- Unique Key: (order_date, category, country)
-- ----------------------------------------------------------------------------
CREATE
OR
REPLACE
TABLE gold_revenue_breakdown (
    order_date DATE COMMENT 'Order date enabling shared date-range filtering across BI dashboards',
    category STRING COMMENT 'Standardized product category name',
    country STRING COMMENT 'ISO-2 country code of the order',
    total_orders BIGINT COMMENT 'Count of validated orders for this date, category, and country',
    cancelled_orders BIGINT COMMENT 'Count of cancelled orders for this date, category, and country',
    total_units_sold BIGINT COMMENT 'Total item quantity across non-cancelled orders',
    net_revenue_usd DECIMAL(16, 2) COMMENT 'Canonical Net Revenue in USD for this date, category, and country',
    net_settled_eur DECIMAL(16, 2) COMMENT 'Informational settled EUR amount (excluded from USD headline revenue)',
    net_settled_gbp DECIMAL(16, 2) COMMENT 'Informational settled GBP amount (excluded from USD headline revenue)'
) COMMENT 'Revenue breakdown by order_date, category, and country (Grain: 1 row per order_date x category x country)';

INSERT
    OVERWRITE gold_revenue_breakdown
SELECT
    order_date,
    category,
    country,
    COUNT(order_id) AS total_orders,
    COUNT(
        CASE
            WHEN order_status = 'CANCELLED' THEN 1
        END
    ) AS cancelled_orders,
    COALESCE(
        SUM(
            CASE
                WHEN order_status <> 'CANCELLED' THEN quantity
                ELSE 0
            END
        ),
        0
    ) AS total_units_sold,
    CAST(
        SUM(net_revenue_usd) AS DECIMAL(16, 2)
    ) AS net_revenue_usd,
    CAST(
        SUM(net_settled_eur) AS DECIMAL(16, 2)
    ) AS net_settled_eur,
    CAST(
        SUM(net_settled_gbp) AS DECIMAL(16, 2)
    ) AS net_settled_gbp
FROM v_order_enriched
GROUP BY
    order_date,
    category,
    country;

-- COMMAND ----------

-- ----------------------------------------------------------------------------
-- GOLD MART 3: gold_payment_success
-- Grain: 1 row per payment_method | Unique Key: payment_method
-- ----------------------------------------------------------------------------
CREATE
OR
REPLACE
TABLE gold_payment_success (
    payment_method STRING COMMENT 'Standardized payment method (Unique Key: CARD, BKASH, PAYPAL, BANK_TRANSFER, COD)',
    total_txns BIGINT COMMENT 'Total validated transactions attempted via this payment method',
    success_txns BIGINT COMMENT 'Count of transactions with txn_status = SUCCESS',
    failed_txns BIGINT COMMENT 'Count of transactions with txn_status = FAILED',
    pending_txns BIGINT COMMENT 'Count of transactions with txn_status = PENDING',
    refunded_txns BIGINT COMMENT 'Count of transactions with txn_status = REFUNDED',
    payment_success_rate DECIMAL(6, 4) COMMENT 'Ratio of success_txns / total_txns across all validated transactions for this method',
    settled_usd_amount DECIMAL(16, 2) COMMENT 'Total USD amount settled (SUCCESS minus REFUNDED) via this payment method'
) COMMENT 'Payment method performance and success rate mart (Grain: 1 row per payment_method; Key: payment_method)';

INSERT
    OVERWRITE gold_payment_success
SELECT
    payment_method,
    COUNT(txn_id) AS total_txns,
    COUNT(
        CASE
            WHEN txn_status = 'SUCCESS' THEN 1
        END
    ) AS success_txns,
    COUNT(
        CASE
            WHEN txn_status = 'FAILED' THEN 1
        END
    ) AS failed_txns,
    COUNT(
        CASE
            WHEN txn_status = 'PENDING' THEN 1
        END
    ) AS pending_txns,
    COUNT(
        CASE
            WHEN txn_status = 'REFUNDED' THEN 1
        END
    ) AS refunded_txns,
    CAST(
        COUNT(
            CASE
                WHEN txn_status = 'SUCCESS' THEN 1
            END
        ) * 1.0 / COUNT(txn_id) AS DECIMAL(6, 4)
    ) AS payment_success_rate,
    CAST(
        COALESCE(
            SUM(
                CASE
                    WHEN currency = 'USD'
                    AND txn_status = 'SUCCESS' THEN amount
                    ELSE 0
                END
            ),
            0
        ) - COALESCE(
            SUM(
                CASE
                    WHEN currency = 'USD'
                    AND txn_status = 'REFUNDED' THEN amount
                    ELSE 0
                END
            ),
            0
        ) AS DECIMAL(16, 2)
    ) AS settled_usd_amount
FROM silver_transactions
GROUP BY
    payment_method
ORDER BY total_txns DESC;

-- COMMAND ----------

-- ----------------------------------------------------------------------------
-- GOLD MART 4: gold_top_customers
-- Grain: 1 row per customer_id (Top 100 by net_revenue_usd) | Unique Key: customer_id
-- ----------------------------------------------------------------------------
CREATE
OR
REPLACE
TABLE gold_top_customers (
    customer_rank INT COMMENT 'Deterministic spend rank (1 = highest net_revenue_usd)',
    customer_id STRING COMMENT 'Unique customer identifier (Unique Key)',
    primary_country STRING COMMENT 'Most frequent order country for this customer',
    total_orders BIGINT COMMENT 'Total validated orders placed by this customer',
    non_cancelled_orders BIGINT COMMENT 'Total non-cancelled orders placed by this customer',
    net_revenue_usd DECIMAL(16, 2) COMMENT 'Total canonical Net Revenue in USD generated by this customer',
    first_order_date DATE COMMENT 'Earliest validated order_date for this customer',
    last_order_date DATE COMMENT 'Most recent validated order_date for this customer'
) COMMENT 'Top 100 customers ranked by canonical net USD spend (Grain: 1 row per customer_id; Key: customer_id)';

INSERT
    OVERWRITE gold_top_customers
WITH
    cust_agg AS (
        SELECT
            customer_id,
            MODE (country) AS primary_country,
            COUNT(order_id) AS total_orders,
            COUNT(
                CASE
                    WHEN order_status <> 'CANCELLED' THEN 1
                END
            ) AS non_cancelled_orders,
            CAST(
                SUM(net_revenue_usd) AS DECIMAL(16, 2)
            ) AS net_revenue_usd,
            MIN(order_date) AS first_order_date,
            MAX(order_date) AS last_order_date
        FROM v_order_enriched
        GROUP BY
            customer_id
    ),
    ranked AS (
        SELECT ROW_NUMBER() OVER (
                ORDER BY net_revenue_usd DESC, customer_id ASC
            ) AS customer_rank, *
        FROM cust_agg
    )
SELECT
    customer_rank,
    customer_id,
    primary_country,
    total_orders,
    non_cancelled_orders,
    net_revenue_usd,
    first_order_date,
    last_order_date
FROM ranked
WHERE
    customer_rank <= 100
ORDER BY customer_rank;

-- COMMAND ----------

-- Verification Cell 1: Row counts and total revenue across Gold Marts
SELECT
    'gold_daily_sales' AS table_name,
    COUNT(*) AS row_count,
    SUM(net_revenue_usd) AS total_net_revenue_usd
FROM gold_daily_sales
UNION ALL
SELECT
    'gold_revenue_breakdown' AS table_name,
    COUNT(*) AS row_count,
    SUM(net_revenue_usd) AS total_net_revenue_usd
FROM gold_revenue_breakdown
UNION ALL
SELECT
    'gold_payment_success' AS table_name,
    COUNT(*) AS row_count,
    SUM(settled_usd_amount) AS total_net_revenue_usd
FROM gold_payment_success
UNION ALL
SELECT
    'gold_top_customers' AS table_name,
    COUNT(*) AS row_count,
    SUM(net_revenue_usd) AS total_net_revenue_usd
FROM gold_top_customers;

-- COMMAND ----------

-- Verification Cell 2: Sample output from gold_daily_sales
SELECT * FROM gold_daily_sales LIMIT 10;

-- COMMAND ----------

-- Verification Cell 3: Sample output from gold_payment_success
SELECT * FROM gold_payment_success;

-- COMMAND ----------

-- Verification Cell 4: Sample output from gold_top_customers
SELECT * FROM gold_top_customers LIMIT 10;