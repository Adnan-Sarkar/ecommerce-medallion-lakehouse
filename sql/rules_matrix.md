# Silver Data Quality Rules Matrix & Processing Precedence

## 1. Processing Precedence (Mutually Exclusive Outcome Partitioning)

To guarantee the accounting invariant **`Bronze Rows = Accepted Silver Rows + Quarantined Rows + Duplicate Losers`** with **zero overlap**, Silver transformations apply the following strict four-step sequence:

1. **Step A — String Normalization & Safe Type Casting (`try_cast`):**
   - Trim leading/trailing whitespace and convert empty strings to `NULL` via `NULLIF(TRIM(col), '')`.
   - Standardize case: `UPPER()` for codes (`order_status`, `country`, `payment_method`, `currency`, `txn_status`) and `INITCAP()` for `category`.
   - Apply `try_cast` for numeric, date, and timestamp fields (`INT`, `DECIMAL(12,2)`, `DATE`, `TIMESTAMP`). Strings that cannot be parsed (e.g., `"two"`, `"abc"`, `"2025-13-45"`) safely evaluate to `NULL` without aborting the Spark job.
2. **Step B — Business Rule Validation (Quarantine First):**
   - Evaluate all field and relationship rules against the normalized/safe-cast record.
   - Any record failing **one or more** rules is routed to `quarantine_orders` or `quarantine_transactions` with a comma-separated `rejection_reason` string listing every violated rule code.
3. **Step C — Deterministic Deduplication (Among Valid Records Only):**
   - Records with `rejection_reason = ''` (100% valid) are partitioned by business key (`order_id` for orders, `txn_id` for transactions) and ordered deterministically by `_row_id ASC`.
   - **Keep-One Rule:** `rn = 1` (earliest `_row_id` in the batch) is written to `silver_orders` / `silver_transactions`.
   - **Duplicate Losers:** `rn > 1` are written to `dup_losers_orders` / `dup_losers_transactions`, along with a flag (`dup_type`) distinguishing `EXACT_DUPLICATE_ROW` (same `_row_hash` as winner) from `DUPLICATE_KEY_DIFF_PAYLOAD` (same business key, different `_row_hash`).
4. **Step D — Cross-Table Referential Integrity (`orphan_order_id`):**
   - `silver_orders` is materialized before `transactions` is validated. Any transaction whose `order_id` does not exist in `silver_orders` is flagged with `orphan_order_id` and routed to `quarantine_transactions`.

---

## 2. Orders Validation Rules (`bronze_orders` → `silver_orders`)

| Rule Code          | Target Column  | Post-Cast Type  | Validation Rule / Allowed Domain                                                         |
| :----------------- | :------------- | :-------------- | :--------------------------------------------------------------------------------------- |
| `null_order_id`    | `order_id`     | `STRING`        | `order_id IS NOT NULL`                                                                   |
| `null_customer_id` | `customer_id`  | `STRING`        | `customer_id IS NOT NULL`                                                                |
| `bad_order_date`   | `order_date`   | `DATE`          | `order_date IS NOT NULL AND order_date BETWEEN DATE '2020-01-01' AND current_date()`     |
| `bad_category`     | `category`     | `STRING`        | `category IN ('Electronics', 'Fashion', 'Home', 'Beauty', 'Sports', 'Books', 'Grocery')` |
| `bad_quantity`     | `quantity`     | `INT`           | `quantity IS NOT NULL AND quantity BETWEEN 1 AND 20`                                     |
| `bad_unit_price`   | `unit_price`   | `DECIMAL(12,2)` | `unit_price IS NOT NULL AND unit_price > 0 AND unit_price <= 5000.00`                    |
| `bad_status`       | `order_status` | `STRING`        | `order_status IN ('PLACED', 'SHIPPED', 'DELIVERED', 'CANCELLED', 'RETURNED')`            |
| `bad_country`      | `country`      | `STRING`        | `country IN ('BD', 'IN', 'US', 'GB', 'DE', 'SG', 'AE')`                                  |

---

## 3. Transactions Validation Rules (`bronze_transactions` → `silver_transactions`)

| Rule Code            | Target Column    | Post-Cast Type  | Validation Rule / Allowed Domain                                                                     |
| :------------------- | :--------------- | :-------------- | :--------------------------------------------------------------------------------------------------- |
| `null_txn_id`        | `txn_id`         | `STRING`        | `txn_id IS NOT NULL`                                                                                 |
| `null_order_id`      | `order_id`       | `STRING`        | `order_id IS NOT NULL`                                                                               |
| `bad_payment_method` | `payment_method` | `STRING`        | `payment_method IN ('CARD', 'BKASH', 'PAYPAL', 'BANK_TRANSFER', 'COD')`                              |
| `bad_amount`         | `amount`         | `DECIMAL(12,2)` | `amount IS NOT NULL AND amount > 0 AND amount <= 100000.00`                                          |
| `bad_currency`       | `currency`       | `STRING`        | `currency IN ('USD', 'EUR', 'GBP')`                                                                  |
| `bad_status`         | `txn_status`     | `STRING`        | `txn_status IN ('SUCCESS', 'FAILED', 'PENDING', 'REFUNDED')`                                         |
| `bad_txn_ts`         | `txn_ts`         | `TIMESTAMP`     | `txn_ts IS NOT NULL AND txn_ts >= TIMESTAMP '2020-01-01 00:00:00' AND txn_ts <= current_timestamp()` |
| `orphan_order_id`    | `order_id`       | `STRING`        | `order_id` must exist in accepted `silver_orders`                                                    |
