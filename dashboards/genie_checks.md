# Databricks Genie Agent — Natural Language to SQL Verification

**Genie Space Scope:** `workspace.ecom_poc` (`gold_daily_sales`, `gold_revenue_breakdown`, `gold_payment_success`, `gold_top_customers`)  
**Screenshot Evidence:** `dashboards/genie_answers.png`

---

## Question 1: Benchmark Window Net Revenue & Order Volume (`2025-01-01` to `2026-06-30`)

- **Natural-Language Prompt:**
  > _"What is the total net_revenue_usd and sum of total_orders in gold_daily_sales where order_date is between 2025-01-01 and 2026-06-30?"_
- **Genie Generated & Trusted Verification SQL:**
  ```sql
  SELECT
    SUM(net_revenue_usd) AS total_net_revenue_usd,
    SUM(total_orders)    AS total_orders_sum
  FROM workspace.ecom_poc.gold_daily_sales
  WHERE order_date BETWEEN '2025-01-01' AND '2026-06-30';
  ```

## Question 2: Top Product Category by Net Revenue (USD)

- **Natural-Language Prompt:**
  > _"Which category has the highest total net_revenue_usd in gold_revenue_breakdown, and what is the amount for each category?"_
- **Genie Generated & Trusted Verification SQL:**
  ```sql
  SELECT
  category,
  SUM(net_revenue_usd) AS total_net_revenue_usd
  FROM workspace.ecom_poc.gold_revenue_breakdown
  WHERE category IS NOT NULL
  GROUP BY category
  ORDER BY total_net_revenue_usd DESC;
  ```

## Question 3: Payment Method Performance & Success Rates

- **Natural-Language Prompt:**
  > _"Show payment_method, total_txns, success_txns, and payment_success_rate from gold_payment_success ordered by total_txns descending."_
- **Genie Generated & Trusted Verification SQL:**
  ```sql
  SELECT
  payment_method,
  total_txns,
  success_txns,
  payment_success_rate
  FROM workspace.ecom_poc.gold_payment_success
  ORDER BY total_txns DESC;
  ```
