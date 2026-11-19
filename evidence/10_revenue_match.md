# Three-Way Revenue & KPI Reconciliation (Databricks SQL vs. AI/BI vs. Power BI)

## 1. Benchmark Filter Specification

- **Date Range Filter (`order_date`):** `2025-01-01` to `2026-06-30` (inclusive)
- **Headline Currency:** `USD` (`net_revenue_usd`)
- **Category & Country Slicers:** `All` selected

## 2. Three-Way Comparison Table

| Reporting Surface / Tool                                 | Source Table(s)                                                      | Date Filter Applied         | Total Validated Orders |           Payment Success Rate | Total Net Revenue (USD) | Variance vs. SQL          |
| :------------------------------------------------------- | :------------------------------------------------------------------- | :-------------------------- | ---------------------: | -----------------------------: | ----------------------: | :------------------------ |
| **1. Databricks SQL (`cross_tool_validation.sql`)**      | `gold_daily_sales` & `gold_revenue_breakdown`                        | `2025-01-01` – `2026-06-30` |              `781,002` | `73.45%` (`679,423 / 925,024`) |          **`$795.93m`** | Baseline (`$0.00`)        |
| **2. Databricks AI/BI Dashboard & Genie**                | `gold_daily_sales`, `gold_revenue_breakdown`, `gold_payment_success` | `2025-01-01` – `2026-06-30` |              `781,002` |                       `73.45%` |          **`$795.93m`** | **`$0.00` (Exact Match)** |
| **3. Power BI Desktop (Native Connector — Import Mode)** | `gold_revenue_breakdown` & `gold_payment_success`                    | `2025-01-01` – `2026-06-30` |              `781,002` |                       `73.45%` |          **`$795.93m`** | **`$0.00` (Exact Match)** |

## 3. Why Import Mode Was Chosen & How Discrepancies Are Prevented

1. **Import Mode vs. DirectQuery:**
   - **Import Mode (Chosen):** Caches the 4 compact Gold summary tables in Power BI's in-memory VertiPaq engine. This delivers sub-second slicer responsiveness and allows the Databricks SQL Warehouse (`wh_ecom_xs`) to auto-stop after refresh rather than burning DBU credits on every visual click.
   - **DirectQuery:** Translates every slicer click into live SQL queries against the Databricks SQL Warehouse, which is suited for multi-billion-row real-time tables but increases latency and compute cost for aggregated Gold marts.
2. **Preventing Cross-Tool Discrepancies:**
   - **No Many-to-One Join Fan-Out:** Transactions are pre-aggregated to the `order_id` grain (`v_order_payment_agg`) before joining to `silver_orders` in `04_gold.sql`.
   - **Ratio-of-Sums DAX Measures:** `Order Cancellation Rate` and `Payment Success Rate` use `DIVIDE(SUM(...), SUM(...))` rather than averaging daily percentages.
   - **Fixed Decimal Precision:** Storing `net_revenue_usd` as `DECIMAL(16,2)` eliminates floating-point rounding drift across Spark SQL, AI/BI, and Power BI.
