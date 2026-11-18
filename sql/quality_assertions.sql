-- ============================================================================
-- quality_assertions.sql: Automated Data Contract Assertions
-- Raises an error if any reconciliation or uniqueness invariant is violated.
-- ============================================================================

USE CATALOG workspace;

USE SCHEMA ecom_poc;

SELECT assert_true (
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
    );

SELECT assert_true (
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
    );

SELECT assert_true (
        (
            SELECT COUNT(*)
            FROM silver_orders
        ) = (
            SELECT COUNT(DISTINCT order_id)
            FROM silver_orders
        ), 'Uniqueness failed: silver_orders contains duplicate order_id values'
    );

SELECT assert_true (
        (
            SELECT COUNT(*)
            FROM silver_transactions
        ) = (
            SELECT COUNT(DISTINCT txn_id)
            FROM silver_transactions
        ), 'Uniqueness failed: silver_transactions contains duplicate txn_id values'
    );