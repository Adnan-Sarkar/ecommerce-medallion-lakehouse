# End-to-End E-Commerce Medallion Lakehouse on Databricks

**Author:** Adnan Sarkar  
**Stack:** Databricks (Unity Catalog, Delta Lake, Serverless Compute, SQL Warehouse, AI/BI, Genie, Lakeflow Jobs) · PySpark · Spark SQL · Power BI Desktop · Python · Git/GitHub

---

## 1. Business Context & Architecture

An e-commerce platform receives daily CSV extracts of orders (`orders.csv`) and payment transactions (`transactions.csv`), each containing **1,000,000 records**. Raw extracts contain missing keys, text inside numeric fields, negative amounts, invalid/future timestamps, inconsistent casing, duplicate records, and orphan order references. This project implements a governed **Bronze → Silver → Gold** medallion lakehouse that preserves raw evidence, enforces deterministic data quality with 100% row-level reconciliation, and powers reconciled Databricks AI/BI and Power BI reporting.

```text
[Local Python Generator (seed=42)]
   ├── orders.csv (1,000,000 rows) ──────┐
   └── transactions.csv (1,000,000 rows) ┴─► [Unity Catalog Volume: /Volumes/workspace/ecom_poc/raw_files/]
                                                 │
                                                 ▼ (01_bronze.py: Lossless STRING + Audit Metadata)
                                           [BRONZE: bronze_orders, bronze_transactions]
                                                 │
                                                 ▼ (02_silver.py: TRY_CAST, 8 Rules, Dedup)
                        ┌────────────────────────┼────────────────────────┐
                        ▼                        ▼                        ▼
              [SILVER: Accepted]        [QUARANTINE: Rejected]     [DUP_LOSERS: Ranked > 1]
                        │                        └──────────┬─────────────┘
                        │                                   ▼ (03_reconciliation.sql)
                        │                     100% Accounting Invariant (Variance = 0)
                        ▼ (04_gold.sql: Order-Grain Pre-Aggregation)
               [GOLD MARTS: daily_sales | revenue_breakdown | payment_success | top_customers]
                        │
          ┌─────────────┼─────────────┐
          ▼             ▼             ▼
   [Databricks SQL] [AI/BI + Genie] [Power BI (Import)]  ──► 3-Way Match: $788,912,881.89
```
