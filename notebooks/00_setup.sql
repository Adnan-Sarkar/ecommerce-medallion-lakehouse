-- ============================================================================
-- 00_setup.sql: Unity Catalog, Schema, and Managed Volume Initialization
-- Naming Standard:
--   Catalog : workspace (default writable Unity Catalog)
--   Schema  : ecom_poc (governed schema for all medallion objects)
--   Volume  : raw_files (immutable landing zone for raw source CSV extracts)
--   Tables  : bronze_*, silver_*, quarantine_*, dup_losers_*, gold_* (snake_case)
-- ============================================================================

USE CATALOG workspace;

CREATE SCHEMA IF NOT EXISTS ecom_poc
COMMENT 'End-to-end e-commerce medallion lakehouse schema (Bronze, Silver, Gold, Quarantine, Audit)';

USE SCHEMA ecom_poc;

CREATE VOLUME IF NOT EXISTS raw_files
COMMENT 'Managed Unity Catalog volume storing raw, unmodified synthetic CSV files';

-- Verify schema and volume creation
SHOW VOLUMES IN workspace.ecom_poc;