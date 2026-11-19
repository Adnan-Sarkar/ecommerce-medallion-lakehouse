# E-Commerce Medallion Lakehouse on Databricks

An end-to-end **Bronze → Silver → Gold** data platform built on Databricks. Two million synthetic order and payment records are ingested, cleaned with explicit rules, reconciled row by row, and served to Databricks AI/BI and Power BI from one revenue definition.

**Stack:** Databricks (Unity Catalog, Delta Lake, serverless notebooks, SQL warehouse, AI/BI, Genie, Lakeflow Jobs), PySpark, Spark SQL, Power BI Desktop, Python, Git

---

## Results at a glance

| Check                                        | Result                                   |
| -------------------------------------------- | ---------------------------------------- |
| Source rows (orders / transactions)          | 1,000,000 / 1,000,000                    |
| Bronze rows equal source rows                | Yes, and a re-run does not double them   |
| Bronze = Accepted + Quarantined + Duplicates | Yes, variance 0, no overlapping rows     |
| Gold marts                                   | 4 tables, each with documented grain     |
| Net revenue: SQL = AI/BI = Power BI          | $795.93M (2025-01-01 to 2026-06-30, USD) |
| Pipeline job (Bronze → Silver → Gold)        | Successful run                           |

---

## 1. Architecture

```mermaid
flowchart TD
    GEN["Python generator<br/>seed 42"]
    ORD["orders.csv<br/>1M rows"]
    TXN["transactions.csv<br/>1M rows"]
    VOL["Unity Catalog volume<br/>/Volumes/workspace/ecom_poc/raw_files/"]

    BRZ["BRONZE<br/>bronze_orders<br/>bronze_transactions"]

    SLV["SILVER<br/>silver_*<br/>accepted rows"]
    QUA["QUARANTINE<br/>quarantine_*<br/>rejected rows"]
    DUP["DUPLICATE LOSERS<br/>dup_losers_*"]

    GLD["GOLD<br/>gold_daily_sales<br/>gold_revenue_breakdown<br/>gold_payment_success<br/>gold_top_customers"]

    SQL["Databricks SQL warehouse"]
    AIBI["AI/BI dashboard + Genie"]
    PBI["Power BI Desktop<br/>(Import)"]

    GEN --> ORD
    GEN --> TXN
    ORD --> VOL
    TXN --> VOL
    VOL -->|"01_bronze.py<br/>all STRING + audit columns"| BRZ
    BRZ -->|"02_silver.py<br/>safe casting, rules, deduplication"| SLV
    BRZ --> QUA
    BRZ --> DUP
    SLV -->|"04_gold.sql<br/>payments aggregated to order grain"| GLD
    GLD --> SQL
    GLD --> AIBI
    GLD --> PBI

    classDef source fill:#E8F0FE,stroke:#4A6FA5,color:#1B2A41
    classDef bronze fill:#F6E3D0,stroke:#B87333,color:#4A2C0A
    classDef silver fill:#E6E9ED,stroke:#7A8793,color:#2B3138
    classDef reject fill:#FBE4E4,stroke:#C0504D,color:#5A1A1A
    classDef gold fill:#FFF3C4,stroke:#C9A227,color:#4D3B00
    classDef bi fill:#E3F4EA,stroke:#3C9D6B,color:#12372A

    class GEN,ORD,TXN,VOL source
    class BRZ bronze
    class SLV silver
    class QUA,DUP reject
    class GLD gold
    class SQL,AIBI,PBI bi
```

---

## 2. Environment

| Item        | Value                                       |
| ----------- | ------------------------------------------- |
| Platform    | Databricks free trial (own email)           |
| Catalog     | `workspace`                                 |
| Schema      | `ecom_poc`                                  |
| Volume      | `raw_files`                                 |
| ETL compute | Serverless notebooks                        |
| BI compute  | One `2X-Small` SQL warehouse with auto-stop |

Setup SQL: [notebooks/00_setup.sql](notebooks/00_setup.sql)

**Naming:** `snake_case` with a layer prefix: `bronze_*`, `silver_*`, `quarantine_*`, `dup_losers_*`, `gold_*`. Audit columns start with `_`.

<img src="evidence/02_catalog_explorer_with_files.png" alt="Catalog Explorer showing schema and volume" width="850">

<img src="evidence/03_compute_warehouse.png" alt="SQL warehouse configuration" width="850">

---

## 3. Source data

Generator: [generator/generate_data.py](generator/generate_data.py) (fixed seed `42`). Full report: [generator/dirty_data_report.md](generator/dirty_data_report.md).

| File               | Columns                                                                                  | Rows      |
| ------------------ | ---------------------------------------------------------------------------------------- | --------- |
| `orders.csv`       | order_id, customer_id, order_date, category, quantity, unit_price, order_status, country | 1,000,000 |
| `transactions.csv` | txn_id, order_id, payment_method, amount, currency, txn_status, txn_ts                   | 1,000,000 |

### Injected dirty data

| Dirty type                   | orders       | transactions |
| ---------------------------- | ------------ | ------------ |
| Null or blank values         | `<n>`        | `<n>`        |
| Text inside numeric fields   | `<n>`        | `<n>`        |
| Negative or out-of-range     | `<n>`        | `<n>`        |
| Invalid or future timestamps | `<n>`        | `<n>`        |
| Inconsistent case/whitespace | `<n>`        | `<n>`        |
| Duplicate keys               | `<n>`        | `<n>`        |
| Orphan order IDs             | n/a          | `<n>`        |
| **Total injected**           | `64,296,605` | `70,212,815` |

Anomalies are kept a small, measured fraction so every rule is exercised while most rows stay valid and the analytics stay realistic.

### Upload

| File               | Data rows | Bytes     | Path                                                     |
| ------------------ | --------- | --------- | -------------------------------------------------------- |
| `orders.csv`       | 1,000,000 | `<bytes>` | `/Volumes/workspace/ecom_poc/raw_files/orders.csv`       |
| `transactions.csv` | 1,000,000 | `<bytes>` | `/Volumes/workspace/ecom_poc/raw_files/transactions.csv` |

<img src="evidence/04_upload_and_counts.png" alt="Upload and row counts" width="850">

### Why raw data and secrets stay out of Git

Git history is permanent and widely cloned, so a leaked token or customer record cannot be recalled. [.gitignore](.gitignore) blocks `*.csv`, `*.parquet`, `.env` and `*.token`. In production I would also use a secret manager, secret scanning, least-privilege grants, encryption, audit logs and column masking.

---

## 4. Bronze: lossless ingestion

Notebook: [notebooks/01_bronze.py](notebooks/01_bronze.py)

Every column is loaded as `STRING` with no schema inference. Bad values stay in Bronze on purpose: it is the untouched record of what the source sent, so nothing is lost and data can be reprocessed if the rules change.

| Audit column   | Purpose                                                                 |
| -------------- | ----------------------------------------------------------------------- |
| `_ingested_at` | Load timestamp                                                          |
| `_source_file` | Source file path (lineage)                                              |
| `_batch_id`    | Deterministic load key, used to replace a batch safely                  |
| `_row_hash`    | SHA-256 of all source columns, tells exact duplicates from changed rows |
| `_row_id`      | Unique id per raw row, makes the reconciliation provable                |

**Idempotent load:** Delta `replaceWhere` on `_batch_id`. Running the load twice leaves both tables at exactly 1,000,000 rows.

<img src="evidence/05_bronze_schema_and_counts_1.png" alt="Bronze schema and counts" width="850">

---

## 5. Silver: validation, quarantine and reconciliation

Notebook: [notebooks/02_silver.py](notebooks/02_silver.py) · Rules: [sql/rules_matrix.md](sql/rules_matrix.md) · Checks: [sql/quality_assertions.sql](sql/quality_assertions.sql)

**Safe casting.** Values are trimmed, blanks become `NULL`, codes are normalised, and `try_cast` converts to `INT`, `DECIMAL`, `DATE` and `TIMESTAMP`. A string that cannot be parsed becomes `NULL`, which fails a rule and sends the row to quarantine.

<img src="evidence/06_silver_conversions_1.png" alt="Before and after type conversion" width="850">

**Rules**

| Dataset      | Rules enforced                                                                                                 |
| ------------ | -------------------------------------------------------------------------------------------------------------- |
| orders       | mandatory IDs, quantity 1-20, unit price > 0, valid non-future date, allowed status, country, category         |
| transactions | mandatory IDs, amount > 0, currency USD/EUR/GBP, allowed method and status, non-future timestamp, order exists |

**Processing order.** Validate first (failures go to `quarantine_*` with a `rejection_reason`), then deduplicate only the valid rows. Each raw row ends in exactly one bucket.

**Deduplication.** `ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY _row_id)`; rank 1 stays in Silver, the rest go to `dup_losers_*`. Losers are tagged `EXACT_DUPLICATE_ROW` (same hash) or `DUPLICATE_KEY_DIFF_PAYLOAD` (same key, different values).

### Reconciliation

`Bronze = accepted Silver + quarantined + duplicate losers`

| Dataset      | Bronze    | Accepted Silver | Quarantined | Duplicate losers | Variance |
| ------------ | --------- | --------------- | ----------- | ---------------- | -------- |
| orders       | 1,000,000 | `958000`        | `32000`     | `10000`          | 0        |
| transactions | 1,000,000 | `925024`        | `65293`     | `9683`           | 0        |

Overlap check (a row in more than one bucket): 0 rows. Coverage check (a Bronze row with no outcome): 0 rows.

<img src="evidence/07_reconciliation_summary_1.png" alt="Orders reconciliation" width="850">

<img src="evidence/07_reconciliation_summary_2.png" alt="Transactions reconciliation" width="850">

---

## 6. Gold: business-ready models

Notebook: [notebooks/04_gold.sql](notebooks/04_gold.sql) · Metrics: [sql/gold_metrics.sql](sql/gold_metrics.sql)

### Revenue definition (`net_revenue_usd`)

- **Source:** `silver_transactions` summed per order first, then joined to `silver_orders`. This prevents multi-payment orders from multiplying values.
- **Orders:** every status except `CANCELLED` counts; cancelled orders contribute $0.
- **Payments:** `SUCCESS` adds the amount, `REFUNDED` subtracts it, `FAILED` and `PENDING` contribute $0. Several successful payments on one order are summed.
- **Currency:** USD only. EUR and GBP are kept in separate columns (no FX source, so no conversion).
- **Example:** SUCCESS $120 + SUCCESS $30 + FAILED $120 + REFUNDED $20 gives $130 net.

### Gold tables

| Table                    | Grain                                     | Key                               | Rows    |
| ------------------------ | ----------------------------------------- | --------------------------------- | ------- |
| `gold_daily_sales`       | one row per `order_date`                  | `order_date`                      | `669`   |
| `gold_revenue_breakdown` | one row per date × category × country     | `(order_date, category, country)` | `32781` |
| `gold_payment_success`   | one row per `payment_method`              | `payment_method`                  | `5`     |
| `gold_top_customers`     | one row per customer (top 100 by revenue) | `customer_id`                     | 100     |

Every table and column has a `COMMENT`. Documented grain and definitions stop readers from summing across grains or averaging percentages instead of using a ratio of sums.

<img src="evidence/08_gold_tables_and_comments.png" alt="Gold tables with comments" width="850">

---

## 7. Dashboards

### Databricks AI/BI

Export: [dashboards/E-Commerce Medallion Executive Dashboard.lvdash.json](dashboards/E-Commerce%20Medallion%20Executive%20Dashboard.lvdash.json). Four KPI counters, a monthly revenue trend, revenue by category and by country, and a shared date-range filter.

<img src="evidence/09_databricks_dashboard.png" alt="Databricks AI/BI dashboard" width="850">

### Genie

Three natural-language questions were checked against hand-written SQL. Details: [dashboards/genie_checks.md](dashboards/genie_checks.md).

<img src="evidence/genie_answers.png" alt="Genie answers" width="850">

### Power BI

File: [powerbi/Power_BI_Dashboard.pbix](powerbi/Power_BI_Dashboard.pbix). Connected to the SQL warehouse in **Import** mode: fast in-memory slicing, and the warehouse can stop after refresh. DirectQuery would run a live query on every click.

```DAX
Total Net Revenue (USD) = SUM ( gold_revenue_breakdown[net_revenue_usd] )
Total Validated Orders  = SUM ( gold_revenue_breakdown[total_orders] )
Cancelled Orders        = SUM ( gold_revenue_breakdown[cancelled_orders] )
Order Cancellation Rate = DIVIDE ( [Cancelled Orders], [Total Validated Orders] )
Payment Success Rate    = DIVIDE ( SUM ( gold_payment_success[success_txns] ),
                                   SUM ( gold_payment_success[total_txns] ) )
```

<img src="evidence/09_powerbi_dashboard.png" alt="Power BI dashboard" width="850">

### Revenue match

Filters: 2025-01-01 to 2026-06-30, USD, all categories and countries. Details: [evidence/10_revenue_match.md](evidence/10_revenue_match.md)

| Source                                                  | Net revenue (USD) | Orders    | Payment success |
| ------------------------------------------------------- | ----------------- | --------- | --------------- |
| Databricks SQL ([query](sql/cross_tool_validation.sql)) | `$795.93M`        | `781.66k` | 73.45%          |
| AI/BI dashboard                                         | 795.93M           | 781.66K   | 73.45%          |
| Power BI                                                | 795.93M           | 782K      | 73.45%          |

Power BI shows 782K only because of display rounding.

---

## 8. Job orchestration and security

### Lakeflow Job

Config: [operations/job_config.json](operations/job_config.json)

`bronze_ingestion → silver_transformation → reconciliation_assertions → gold_marts`, on serverless compute, with 2 retries (1-minute interval), failure email notification and no recurring schedule.

Tasks run only when their upstream tasks succeed, so Gold is skipped if Silver or the reconciliation checks fail and dashboards never show unvalidated numbers.

<img src="evidence/11_lakeflow_job_run_1.png" alt="Lakeflow job run" width="850">

### Access control

Grants: [sql/grants.sql](sql/grants.sql). The reporting role can read the four `gold_*` tables only, with no access to Bronze, Silver, quarantine or the volume. The customer ID column on `gold_top_customers` has a masking function and Unity Catalog tags.

<img src="evidence/permissions_evidence.png" alt="Permissions" width="850">

### Cost control

Warehouse stopped, no active schedules, no extra cloud resources, and remaining credits checked before the trial ends. Checklist: [operations/cleanup.md](operations/cleanup.md)

<img src="evidence/final_credits.png" alt="Remaining trial credits" width="850">

---

## 9. Run it yourself

1. Run `notebooks/00_setup.sql` in a Databricks workspace.
2. Run `python generator/generate_data.py` and upload both CSVs to `/Volumes/workspace/ecom_poc/raw_files/`.
3. Run `01_bronze.py`, `02_silver.py`, `03_reconciliation.sql`, `04_gold.sql` in order, or run the Lakeflow Job.
4. Run `sql/cross_tool_validation.sql` and compare with the dashboards.

---

## 10. Repository structure

```text
.
├── README.md
├── .gitignore
├── dashboards/    AI/BI export, Genie checks
├── evidence/      screenshots and revenue match
├── generator/     seeded generator, dirty-data report
├── notebooks/     setup, bronze, silver, reconciliation, gold
├── operations/    job config, cleanup, credits
├── powerbi/       .pbix and screenshot
└── sql/           rules, assertions, metrics, grants, validation
```

---

## 11. Limitations

- **Currency:** EUR and GBP are reported separately, not converted to USD.
- **Payment success rate** comes from a table without a date, so it ignores the date, country and category filters.
- **Orphans:** a transaction whose order was quarantined is also counted as an orphan.
