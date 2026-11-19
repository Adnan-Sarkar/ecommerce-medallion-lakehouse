-- ============================================================================
-- grants.sql: RBAC + ABAC Governance in Unity Catalog
--   1. RBAC: Least-privilege SELECT access strictly on Gold marts
--   2. ABAC: Governed Unity Catalog Attribute Tags + Dynamic Column Masking
-- ============================================================================

USE CATALOG workspace;

USE SCHEMA ecom_poc;

-- ----------------------------------------------------------------------------
-- PART 1: RBAC (Role-Based Access Control) — Gold-Only Reporting Access
-- ----------------------------------------------------------------------------
GRANT USE CATALOG ON CATALOG workspace TO `reporting_analysts`;

GRANT
USE SCHEMA ON SCHEMA workspace.ecom_poc TO `reporting_analysts`;

GRANT
SELECT ON
TABLE workspace.ecom_poc.gold_daily_sales TO `reporting_analysts`;

GRANT
SELECT ON
TABLE workspace.ecom_poc.gold_revenue_breakdown TO `reporting_analysts`;

GRANT
SELECT ON
TABLE workspace.ecom_poc.gold_payment_success TO `reporting_analysts`;

GRANT
SELECT ON
TABLE workspace.ecom_poc.gold_top_customers TO `reporting_analysts`;

-- Note: No grants are issued on raw_files, bronze_*, silver_*, quarantine_*, or dup_losers_*.

-- ----------------------------------------------------------------------------
-- PART 2: ABAC (Attribute-Based Access Control) — Tags & Dynamic Column Masking
-- ----------------------------------------------------------------------------
-- 2a. Apply attribute tags at table & column level for policy-driven governance
ALTER TABLE workspace.ecom_poc.bronze_orders
SET
    TAGS (
        'medallion_layer' = 'bronze',
        'sensitivity' = 'raw_restricted'
    );

ALTER TABLE workspace.ecom_poc.silver_orders
SET
    TAGS (
        'medallion_layer' = 'silver',
        'sensitivity' = 'internal_pii'
    );

ALTER TABLE workspace.ecom_poc.gold_daily_sales
SET
    TAGS (
        'medallion_layer' = 'gold',
        'sensitivity' = 'reporting_safe'
    );

ALTER TABLE workspace.ecom_poc.gold_revenue_breakdown
SET
    TAGS (
        'medallion_layer' = 'gold',
        'sensitivity' = 'reporting_safe'
    );

ALTER TABLE workspace.ecom_poc.gold_payment_success
SET
    TAGS (
        'medallion_layer' = 'gold',
        'sensitivity' = 'reporting_safe'
    );

ALTER TABLE workspace.ecom_poc.gold_top_customers
SET
    TAGS (
        'medallion_layer' = 'gold',
        'sensitivity' = 'masked_pii'
    );

ALTER TABLE workspace.ecom_poc.gold_top_customers
ALTER COLUMN customer_id
SET
    TAGS (
        'pii_type' = 'customer_identifier'
    );

-- 2b. Create a Unity Catalog Dynamic Column Masking function for PII protection
CREATE OR REPLACE FUNCTION workspace.ecom_poc.mask_customer_id(cust_id STRING)
RETURNS STRING
COMMENT 'ABAC dynamic mask: exposes full customer_id only to data_engineers; masks for reporting consumers'
RETURN CASE
  WHEN is_account_group_member('data_engineers') THEN cust_id
  ELSE CONCAT('CUST-***', RIGHT(cust_id, 3))
END;

-- 2c. Bind the dynamic mask to gold_top_customers.customer_id
ALTER TABLE workspace.ecom_poc.gold_top_customers
ALTER COLUMN customer_id
SET
    MASK workspace.ecom_poc.mask_customer_id;

-- ----------------------------------------------------------------------------
-- PART 3: Audit & Verification Queries
-- ----------------------------------------------------------------------------
SHOW GRANTS ON SCHEMA workspace.ecom_poc;

SHOW GRANTS ON TABLE workspace.ecom_poc.gold_daily_sales;

SELECT
    customer_rank,
    customer_id,
    net_revenue_usd
FROM workspace.ecom_poc.gold_top_customers
LIMIT 5;