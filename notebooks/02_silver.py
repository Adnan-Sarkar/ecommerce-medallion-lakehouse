# Databricks notebook source
# ============================================================================
# 02_silver.py: Silver Cleaning, Safe Casting, Quarantine & Deduplication
# ============================================================================

CATALOG = "workspace"
SCHEMA = "ecom_poc"

spark.sql(f"USE CATALOG {CATALOG}")
spark.sql(f"USE SCHEMA {SCHEMA}")

# ----------------------------------------------------------------------------
# 1. ORDERS: Safe Casting & Normalization
# ----------------------------------------------------------------------------
spark.sql("""
CREATE OR REPLACE TEMP VIEW v_orders_typed AS
SELECT
  _row_id,
  _row_hash,
  _batch_id,
  _source_file,
  _ingested_at,
  order_date   AS raw_order_date,
  quantity     AS raw_quantity,
  unit_price   AS raw_unit_price,
  order_status AS raw_order_status,
  category     AS raw_category,
  country      AS raw_country,
  NULLIF(TRIM(order_id), '')                           AS order_id,
  NULLIF(TRIM(customer_id), '')                        AS customer_id,
  TRY_CAST(NULLIF(TRIM(order_date), '') AS DATE)       AS order_date,
  INITCAP(NULLIF(TRIM(category), ''))                  AS category,
  TRY_CAST(NULLIF(TRIM(quantity), '') AS INT)          AS quantity,
  TRY_CAST(NULLIF(TRIM(unit_price), '') AS DECIMAL(12,2)) AS unit_price,
  UPPER(NULLIF(TRIM(order_status), ''))                AS order_status,
  UPPER(NULLIF(TRIM(country), ''))                     AS country
FROM bronze_orders
""")

# Flag Orders against the 8 Business Rules
spark.sql("""
CREATE OR REPLACE TEMP VIEW v_orders_flagged AS
SELECT
  *,
  CONCAT_WS(',',
    IF(order_id IS NULL, 'null_order_id', NULL),
    IF(customer_id IS NULL, 'null_customer_id', NULL),
    IF(order_date IS NULL OR order_date < DATE '2020-01-01' OR order_date > current_date(), 'bad_order_date', NULL),
    IF(category IS NULL OR category NOT IN ('Electronics', 'Fashion', 'Home', 'Beauty', 'Sports', 'Books', 'Grocery'), 'bad_category', NULL),
    IF(quantity IS NULL OR quantity NOT BETWEEN 1 AND 20, 'bad_quantity', NULL),
    IF(unit_price IS NULL OR unit_price <= 0 OR unit_price > 5000.00, 'bad_unit_price', NULL),
    IF(order_status IS NULL OR order_status NOT IN ('PLACED', 'SHIPPED', 'DELIVERED', 'CANCELLED', 'RETURNED'), 'bad_status', NULL),
    IF(country IS NULL OR country NOT IN ('BD', 'IN', 'US', 'GB', 'DE', 'SG', 'AE'), 'bad_country', NULL)
  ) AS rejection_reason
FROM v_orders_typed
""")

# Write Quarantine Orders (all rows failing >= 1 validation rule)
spark.sql("""
CREATE OR REPLACE TABLE quarantine_orders
COMMENT 'Rejected order records failing one or more Silver validation rules'
AS
SELECT * FROM v_orders_flagged WHERE rejection_reason <> ''
""")

# Rank Valid Orders deterministically by _row_id ASC and compare _row_hash to winner
spark.sql("""
CREATE OR REPLACE TEMP VIEW v_orders_valid_ranked AS
SELECT
  *,
  ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY _row_id ASC) AS rn,
  FIRST_VALUE(_row_hash) OVER (PARTITION BY order_id ORDER BY _row_id ASC) AS winner_row_hash
FROM v_orders_flagged
WHERE rejection_reason = ''
""")

# Write Accepted Silver Orders (rn = 1)
spark.sql("""
CREATE OR REPLACE TABLE silver_orders
COMMENT 'Validated, strongly-typed, deduplicated orders (1 row per unique order_id)'
AS
SELECT
  order_id,
  customer_id,
  order_date,
  category,
  quantity,
  unit_price,
  CAST(quantity * unit_price AS DECIMAL(14,2)) AS order_line_total,
  order_status,
  country,
  _row_id,
  _row_hash,
  _batch_id,
  _source_file,
  _ingested_at
FROM v_orders_valid_ranked
WHERE rn = 1
""")

# Write Duplicate Losers for Orders (rn > 1), classifying exact vs key-only duplicates
spark.sql("""
CREATE OR REPLACE TABLE dup_losers_orders
COMMENT 'Valid order records excluded due to duplicate order_id business key'
AS
SELECT
  *,
  CASE
    WHEN _row_hash = winner_row_hash THEN 'EXACT_DUPLICATE_ROW'
    ELSE 'DUPLICATE_KEY_DIFF_PAYLOAD'
  END AS dup_type
FROM v_orders_valid_ranked
WHERE rn > 1
""")

# ----------------------------------------------------------------------------
# 2. TRANSACTIONS: Safe Casting, Normalization & Orphan Check vs silver_orders
# ----------------------------------------------------------------------------
spark.sql("""
CREATE OR REPLACE TEMP VIEW v_txns_typed AS
SELECT
  t._row_id,
  t._row_hash,
  t._batch_id,
  t._source_file,
  t._ingested_at,
  t.amount         AS raw_amount,
  t.txn_ts         AS raw_txn_ts,
  t.payment_method AS raw_payment_method,
  t.currency       AS raw_currency,
  t.txn_status     AS raw_txn_status,
  NULLIF(TRIM(t.txn_id), '')                             AS txn_id,
  NULLIF(TRIM(t.order_id), '')                           AS order_id,
  UPPER(NULLIF(TRIM(t.payment_method), ''))              AS payment_method,
  TRY_CAST(NULLIF(TRIM(t.amount), '') AS DECIMAL(12,2))  AS amount,
  UPPER(NULLIF(TRIM(t.currency), ''))                    AS currency,
  UPPER(NULLIF(TRIM(t.txn_status), ''))                  AS txn_status,
  TRY_CAST(NULLIF(TRIM(t.txn_ts), '') AS TIMESTAMP)      AS txn_ts,
  CASE WHEN so.order_id IS NOT NULL THEN TRUE ELSE FALSE END AS has_valid_order
FROM bronze_transactions t
LEFT JOIN silver_orders so
  ON NULLIF(TRIM(t.order_id), '') = so.order_id
""")

# Flag Transactions against the 8 Business Rules (including orphan_order_id)
spark.sql("""
CREATE OR REPLACE TEMP VIEW v_txns_flagged AS
SELECT
  *,
  CONCAT_WS(',',
    IF(txn_id IS NULL, 'null_txn_id', NULL),
    IF(order_id IS NULL, 'null_order_id', NULL),
    IF(payment_method IS NULL OR payment_method NOT IN ('CARD', 'BKASH', 'PAYPAL', 'BANK_TRANSFER', 'COD'), 'bad_payment_method', NULL),
    IF(amount IS NULL OR amount <= 0 OR amount > 100000.00, 'bad_amount', NULL),
    IF(currency IS NULL OR currency NOT IN ('USD', 'EUR', 'GBP'), 'bad_currency', NULL),
    IF(txn_status IS NULL OR txn_status NOT IN ('SUCCESS', 'FAILED', 'PENDING', 'REFUNDED'), 'bad_status', NULL),
    IF(txn_ts IS NULL OR txn_ts < TIMESTAMP '2020-01-01 00:00:00' OR txn_ts > current_timestamp(), 'bad_txn_ts', NULL),
    IF(order_id IS NOT NULL AND NOT has_valid_order, 'orphan_order_id', NULL)
  ) AS rejection_reason
FROM v_txns_typed
""")

# Write Quarantine Transactions
spark.sql("""
CREATE OR REPLACE TABLE quarantine_transactions
COMMENT 'Rejected transaction records failing one or more Silver validation or referential rules'
AS
SELECT * FROM v_txns_flagged WHERE rejection_reason <> ''
""")

# Rank Valid Transactions deterministically by _row_id ASC
spark.sql("""
CREATE OR REPLACE TEMP VIEW v_txns_valid_ranked AS
SELECT
  *,
  ROW_NUMBER() OVER (PARTITION BY txn_id ORDER BY _row_id ASC) AS rn,
  FIRST_VALUE(_row_hash) OVER (PARTITION BY txn_id ORDER BY _row_id ASC) AS winner_row_hash
FROM v_txns_flagged
WHERE rejection_reason = ''
""")

# Write Accepted Silver Transactions (rn = 1)
spark.sql("""
CREATE OR REPLACE TABLE silver_transactions
COMMENT 'Validated, strongly-typed, deduplicated transactions linked to accepted silver_orders'
AS
SELECT
  txn_id,
  order_id,
  payment_method,
  amount,
  currency,
  txn_status,
  txn_ts,
  _row_id,
  _row_hash,
  _batch_id,
  _source_file,
  _ingested_at
FROM v_txns_valid_ranked
WHERE rn = 1
""")

# Write Duplicate Losers for Transactions (rn > 1)
spark.sql("""
CREATE OR REPLACE TABLE dup_losers_transactions
COMMENT 'Valid transaction records excluded due to duplicate txn_id business key'
AS
SELECT
  *,
  CASE
    WHEN _row_hash = winner_row_hash THEN 'EXACT_DUPLICATE_ROW'
    ELSE 'DUPLICATE_KEY_DIFF_PAYLOAD'
  END AS dup_type
FROM v_txns_valid_ranked
WHERE rn > 1
""")

# Display Evidence: Before/After Safe Casting Examples & Rule Counts
display(spark.sql("""
SELECT raw_quantity, quantity, raw_unit_price, unit_price, raw_order_date, order_date, rejection_reason
FROM quarantine_orders
LIMIT 15
"""))

display(spark.sql("""
SELECT rejection_reason, COUNT(*) AS row_count
FROM quarantine_orders
GROUP BY rejection_reason
ORDER BY row_count DESC
"""))

display(spark.sql("""
SELECT rejection_reason, COUNT(*) AS row_count
FROM quarantine_transactions
GROUP BY rejection_reason
ORDER BY row_count DESC
"""))
