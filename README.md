# E-Commerce Medallion Lakehouse on Databricks

**Architecture:** Unity Catalog · Delta Lake (Bronze → Silver → Gold) · Databricks AI/BI · Genie · Power BI · Lakeflow Jobs

## Project Overview

An end-to-end production-style e-commerce data lakehouse built on Databricks using the Medallion Architecture:

- **Landing Zone (`raw_files` Volume):** Stores immutable daily CSV extracts (`orders.csv` and `transactions.csv`, 1,000,000 records each).
- **Bronze Layer:** Lossless `STRING` ingestion with cryptographic row hashing (`_row_hash`), batch lineage (`_batch_id`), and idempotent reload protection.
- **Silver Layer:** Safe type casting (`TRY_CAST`), rule-based quarantine routing (`rejection_reason`), deterministic deduplication, and 100% row-level accounting reconciliation (`Bronze = Silver + Quarantine + Duplicate Losers`).
- **Gold Layer:** Governed analytics marts (`gold_daily_sales`, `gold_revenue_breakdown`, `gold_payment_success`, `gold_top_customers`) preventing many-to-one fan-out and powering reconciled Databricks AI/BI and Power BI dashboards.
