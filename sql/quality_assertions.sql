-- ============================================================================
-- quality_assertions.sql: Automated Data Contract Assertions
-- Raises a fatal error if any reconciliation or uniqueness invariant fails,
-- and returns 'PASSED' for every invariant when valid.
-- ============================================================================

USE CATALOG workspace;

USE SCHEMA ecom_poc;

SELECT '1. Orders Row Reconciliation (Bronze = Silver + Quarantine + Dup Losers)' AS assertion_check, IF(
        assert_true (
            (
                SELECT COUNT(*)
                FROM bronze_orders
            ) = (
                SELECT COUNT(*)
                FROM silver_orders
            ) + (
                SELECT COUNT(*)
                FROM quarantine_orders
            ) + (
                SELECT COUNT(*)
                FROM dup_losers_orders
            ), 'Orders reconciliation failed: Bronze != Silver + Quarantine + Dup Losers'
        ) IS NULL, 'PASSED', 'FAILED'
    ) AS status
UNION ALL
SELECT '2. Transactions Row Reconciliation (Bronze = Silver + Quarantine + Dup Losers)' AS assertion_check, IF(
        assert_true (
            (
                SELECT COUNT(*)
                FROM bronze_transactions
            ) = (
                SELECT COUNT(*)
                FROM silver_transactions
            ) + (
                SELECT COUNT(*)
                FROM quarantine_transactions
            ) + (
                SELECT COUNT(*)
                FROM dup_losers_transactions
            ), 'Transactions reconciliation failed: Bronze != Silver + Quarantine + Dup Losers'
        ) IS NULL, 'PASSED', 'FAILED'
    ) AS status
UNION ALL
SELECT '3. Silver Orders Primary Key Uniqueness (order_id)' AS assertion_check, IF(
        assert_true (
            (
                SELECT COUNT(*)
                FROM silver_orders
            ) = (
                SELECT COUNT(DISTINCT order_id)
                FROM silver_orders
            ), 'Uniqueness failed: silver_orders contains duplicate order_id values'
        ) IS NULL, 'PASSED', 'FAILED'
    ) AS status
UNION ALL
SELECT '4. Silver Transactions Primary Key Uniqueness (txn_id)' AS assertion_check, IF(
        assert_true (
            (
                SELECT COUNT(*)
                FROM silver_transactions
            ) = (
                SELECT COUNT(DISTINCT txn_id)
                FROM silver_transactions
            ), 'Uniqueness failed: silver_transactions contains duplicate txn_id values'
        ) IS NULL, 'PASSED', 'FAILED'
    ) AS status;