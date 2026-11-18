# Dirty Data Inventory Report

- **Random Seed:** `42`
- **Orders File:** `orders.csv` — `1,000,000` data rows (`64,296,605` bytes)
- **Transactions File:** `transactions.csv` — `1,000,000` data rows (`70,212,815` bytes)

## Injected Anomaly Breakdown

| File | Dirty Category / Anomaly Type | Target Field(s) | Injected Count | % of 1,000,000 Rows |
| :--- | :--- | :--- | ---: | ---: |
| `orders.csv` | Null / blank customer_id | `customer_id` | 4,000 | 0.40% |
| `orders.csv` | Null / blank country | `country` | 3,000 | 0.30% |
| `orders.csv` | Text inside numeric field | `quantity` | 4,000 | 0.40% |
| `orders.csv` | Text inside numeric field | `unit_price` | 3,000 | 0.30% |
| `orders.csv` | Negative or out-of-range value | `quantity` | 4,000 | 0.40% |
| `orders.csv` | Negative or out-of-range value | `unit_price` | 3,000 | 0.30% |
| `orders.csv` | Malformed date string | `order_date` | 4,000 | 0.40% |
| `orders.csv` | Future date (> current_date) | `order_date` | 3,000 | 0.30% |
| `orders.csv` | Inconsistent case / whitespace (recoverable) | `order_status, category, country` | 12,000 | 1.20% |
| `orders.csv` | Invalid status / category label | `order_status, category` | 4,000 | 0.40% |
| `orders.csv` | Exact duplicate rows | `order_id (all columns identical)` | 5,000 | 0.50% |
| `orders.csv` | Duplicate business keys (modified payload) | `order_id` | 5,000 | 0.50% |
| `transactions.csv` | Null / blank payment_method | `payment_method` | 3,500 | 0.35% |
| `transactions.csv` | Null / blank txn_ts | `txn_ts` | 3,000 | 0.30% |
| `transactions.csv` | Text inside numeric field | `amount` | 4,000 | 0.40% |
| `transactions.csv` | Negative or zero amount | `amount` | 4,000 | 0.40% |
| `transactions.csv` | Malformed timestamp string | `txn_ts` | 3,500 | 0.35% |
| `transactions.csv` | Future timestamp (> current_timestamp) | `txn_ts` | 3,000 | 0.30% |
| `transactions.csv` | Inconsistent case / whitespace (recoverable) | `payment_method, txn_status, currency` | 12,000 | 1.20% |
| `transactions.csv` | Unsupported currency code | `currency` | 3,000 | 0.30% |
| `transactions.csv` | Orphan order_id (not in orders.csv) | `order_id` | 10,000 | 1.00% |
| `transactions.csv` | Exact duplicate rows | `txn_id (all columns identical)` | 5,000 | 0.50% |
| `transactions.csv` | Duplicate business keys (modified payload) | `txn_id` | 5,000 | 0.50% |

## Why Injected Anomalies Remain a Small, Measured Fraction
1. **Preserves Analytical Signal:** Keeping hard errors at ~3.8%–4.2% ensures ~95% of records pass into Silver and Gold so downstream BI charts reflect realistic seasonal trends, category splits, and customer rankings.
2. **Deterministic Auditability:** Because exact counts are seeded and logged before upload, Silver quarantine and deduplication counts can be reconciled against known ground-truth injection numbers.
