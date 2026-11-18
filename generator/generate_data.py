"""
Reproducible Synthetic E-Commerce Data Generator
Generates:
  - data_local/orders.csv (1,000,000 data rows + header)
  - data_local/transactions.csv (1,000,000 data rows + header)
  - generator/dirty_data_report.md (Measured inventory of injected dirty records)
"""

import os
import numpy as np
import pandas as pd

SEED = 42
N_ROWS = 1_000_000
BASE_ROWS = 990_000          # 990,000 unique base keys
EXACT_DUP_ROWS = 5_000       # 5,000 exact row copies
KEY_DUP_ROWS = 5_000         # 5,000 duplicate business keys with modified attributes
assert BASE_ROWS + EXACT_DUP_ROWS + KEY_DUP_ROWS == N_ROWS

OUT_DIR = os.path.join(os.path.dirname(__file__), "..", "data_local")
REPORT_PATH = os.path.join(os.path.dirname(__file__), "dirty_data_report.md")
os.makedirs(OUT_DIR, exist_ok=True)

rng = np.random.default_rng(SEED)

# Clean domain definitions
CATEGORIES = ["Electronics", "Fashion", "Home", "Beauty", "Sports", "Books", "Grocery"]
CAT_PROBS = [0.22, 0.20, 0.16, 0.12, 0.10, 0.10, 0.10]
ORDER_STATUSES = ["PLACED", "SHIPPED", "DELIVERED", "CANCELLED", "RETURNED"]
ORDER_STATUS_PROBS = [0.12, 0.18, 0.52, 0.10, 0.08]
COUNTRIES = ["BD", "IN", "US", "GB", "DE", "SG", "AE"]
COUNTRY_PROBS = [0.20, 0.18, 0.25, 0.12, 0.10, 0.08, 0.07]

PAYMENT_METHODS = ["CARD", "BKASH", "PAYPAL", "BANK_TRANSFER", "COD"]
PM_PROBS = [0.38, 0.22, 0.18, 0.12, 0.10]
TXN_STATUSES = ["SUCCESS", "FAILED", "PENDING", "REFUNDED"]
TXN_STATUS_PROBS = [0.74, 0.12, 0.08, 0.06]
CURRENCIES = ["USD", "EUR", "GBP"]
CURR_PROBS = [0.70, 0.18, 0.12]


def generate_orders() -> tuple[pd.DataFrame, list[dict]]:
    print("Generating base orders...")
    base_ids = [f"ORD{i:08d}" for i in range(1, BASE_ROWS + 1)]
    cust_ids = [f"CUST{c:06d}" for c in rng.integers(1, 150_001, size=BASE_ROWS)]

    # Dates between 2025-01-01 and 2026-10-31 (668 days)
    day_offsets = rng.integers(0, 669, size=BASE_ROWS)
    order_dates = (pd.to_datetime("2025-01-01") + pd.to_timedelta(day_offsets, unit="D")).strftime("%Y-%m-%d")

    categories = rng.choice(CATEGORIES, size=BASE_ROWS, p=CAT_PROBS)
    quantities = rng.integers(1, 21, size=BASE_ROWS)
    unit_prices = np.round(rng.uniform(5.0, 2500.0, size=BASE_ROWS), 2)
    statuses = rng.choice(ORDER_STATUSES, size=BASE_ROWS, p=ORDER_STATUS_PROBS)
    countries = rng.choice(COUNTRIES, size=BASE_ROWS, p=COUNTRY_PROBS)

    df = pd.DataFrame({
        "order_id": base_ids,
        "customer_id": cust_ids,
        "order_date": order_dates,
        "category": categories,
        "quantity": quantities.astype(str),
        "unit_price": [f"{p:.2f}" for p in unit_prices],
        "order_status": statuses,
        "country": countries,
    })

    # Disjoint index pools for anomaly injection on base rows
    perm = rng.permutation(BASE_ROWS)
    idx_null_cust = perm[0:4_000]
    idx_null_country = perm[4_000:7_000]
    idx_text_qty = perm[7_000:11_000]
    idx_text_price = perm[11_000:14_000]
    idx_neg_qty = perm[14_000:18_000]
    idx_range_price = perm[18_000:21_000]
    idx_bad_date = perm[21_000:25_000]
    idx_future_date = perm[25_000:28_000]
    idx_messy_case = perm[28_000:40_000]
    idx_bad_status = perm[40_000:42_000]
    idx_bad_cat = perm[42_000:44_000]

    # 1. Null / blank values
    df.loc[idx_null_cust, "customer_id"] = ""
    df.loc[idx_null_country, "country"] = "   "

    # 2. Text inside numeric fields
    df.loc[idx_text_qty, "quantity"] = rng.choice(["two", "five", "N/A", "ten"], size=len(idx_text_qty))
    df.loc[idx_text_price, "unit_price"] = rng.choice(["free", "TBD", "N/A", "unknown"], size=len(idx_text_price))

    # 3. Negative or out-of-range numeric values
    df.loc[idx_neg_qty, "quantity"] = rng.choice(["-5", "0", "-1", "999"], size=len(idx_neg_qty))
    df.loc[idx_range_price, "unit_price"] = rng.choice(["-45.00", "0.00", "99999.99", "-1.50"], size=len(idx_range_price))

    # 4. Invalid / future timestamps
    df.loc[idx_bad_date, "order_date"] = rng.choice(["2025-13-45", "not-a-date", "2025/99/99", "0000-00-00"], size=len(idx_bad_date))
    df.loc[idx_future_date, "order_date"] = rng.choice(["2029-12-31", "2030-06-15", "2028-01-01"], size=len(idx_future_date))

    # 5. Inconsistent case / whitespace (recoverable by normalization in Silver)
    df.loc[idx_messy_case, "order_status"] = rng.choice([" delivered ", "placed", "  Shipped", "cancelled "], size=len(idx_messy_case))
    df.loc[idx_messy_case, "category"] = rng.choice([" electronics ", "FASHION", "  home  ", "books "], size=len(idx_messy_case))
    df.loc[idx_messy_case, "country"] = rng.choice([" bd ", "us", " gb ", "in "], size=len(idx_messy_case))

    # Invalid domain labels (quarantined in Silver)
    df.loc[idx_bad_status, "order_status"] = rng.choice(["UNKNOWN_STATUS", "LOST", "HOLD"], size=len(idx_bad_status))
    df.loc[idx_bad_cat, "category"] = rng.choice(["Automotive", "Crypto", "InvalidCat"], size=len(idx_bad_cat))

    # 6. Duplicate rows:
    # 6a. Exact duplicate rows (sampled from clean range perm[100_000:105_000])
    exact_dups = df.iloc[perm[100_000:100_000 + EXACT_DUP_ROWS]].copy()

    # 6b. Duplicate business keys with altered values (sampled from clean range perm[105_000:110_000])
    key_dups = df.iloc[perm[105_000:105_000 + KEY_DUP_ROWS]].copy()
    key_dups["order_status"] = "DELIVERED"
    key_dups["quantity"] = "3"

    full_df = pd.concat([df, exact_dups, key_dups], ignore_index=True)
    full_df = full_df.iloc[rng.permutation(N_ROWS)].reset_index(drop=True)
    assert len(full_df) == N_ROWS, f"Expected {N_ROWS}, got {len(full_df)}"

    stats = [
        {"file": "orders.csv", "type": "Null / blank customer_id", "field": "customer_id", "count": len(idx_null_cust), "pct": len(idx_null_cust) / N_ROWS * 100},
        {"file": "orders.csv", "type": "Null / blank country", "field": "country", "count": len(idx_null_country), "pct": len(idx_null_country) / N_ROWS * 100},
        {"file": "orders.csv", "type": "Text inside numeric field", "field": "quantity", "count": len(idx_text_qty), "pct": len(idx_text_qty) / N_ROWS * 100},
        {"file": "orders.csv", "type": "Text inside numeric field", "field": "unit_price", "count": len(idx_text_price), "pct": len(idx_text_price) / N_ROWS * 100},
        {"file": "orders.csv", "type": "Negative or out-of-range value", "field": "quantity", "count": len(idx_neg_qty), "pct": len(idx_neg_qty) / N_ROWS * 100},
        {"file": "orders.csv", "type": "Negative or out-of-range value", "field": "unit_price", "count": len(idx_range_price), "pct": len(idx_range_price) / N_ROWS * 100},
        {"file": "orders.csv", "type": "Malformed date string", "field": "order_date", "count": len(idx_bad_date), "pct": len(idx_bad_date) / N_ROWS * 100},
        {"file": "orders.csv", "type": "Future date (> current_date)", "field": "order_date", "count": len(idx_future_date), "pct": len(idx_future_date) / N_ROWS * 100},
        {"file": "orders.csv", "type": "Inconsistent case / whitespace (recoverable)", "field": "order_status, category, country", "count": len(idx_messy_case), "pct": len(idx_messy_case) / N_ROWS * 100},
        {"file": "orders.csv", "type": "Invalid status / category label", "field": "order_status, category", "count": len(idx_bad_status) + len(idx_bad_cat), "pct": (len(idx_bad_status) + len(idx_bad_cat)) / N_ROWS * 100},
        {"file": "orders.csv", "type": "Exact duplicate rows", "field": "order_id (all columns identical)", "count": EXACT_DUP_ROWS, "pct": EXACT_DUP_ROWS / N_ROWS * 100},
        {"file": "orders.csv", "type": "Duplicate business keys (modified payload)", "field": "order_id", "count": KEY_DUP_ROWS, "pct": KEY_DUP_ROWS / N_ROWS * 100},
    ]
    return full_df, stats


def generate_transactions() -> tuple[pd.DataFrame, list[dict]]:
    print("Generating base transactions...")
    base_txn_ids = [f"TXN{i:08d}" for i in range(1, BASE_ROWS + 1)]
    ref_order_nums = rng.integers(1, BASE_ROWS + 1, size=BASE_ROWS)
    order_ids = [f"ORD{n:08d}" for n in ref_order_nums]

    methods = rng.choice(PAYMENT_METHODS, size=BASE_ROWS, p=PM_PROBS)
    amounts = np.round(rng.uniform(5.0, 5000.0, size=BASE_ROWS), 2)
    currencies = rng.choice(CURRENCIES, size=BASE_ROWS, p=CURR_PROBS)
    statuses = rng.choice(TXN_STATUSES, size=BASE_ROWS, p=TXN_STATUS_PROBS)

    sec_offsets = rng.integers(0, 669 * 86400, size=BASE_ROWS)
    txn_ts = (pd.to_datetime("2025-01-01 00:00:00") + pd.to_timedelta(sec_offsets, unit="s")).strftime("%Y-%m-%d %H:%M:%S")

    df = pd.DataFrame({
        "txn_id": base_txn_ids,
        "order_id": order_ids,
        "payment_method": methods,
        "amount": [f"{a:.2f}" for a in amounts],
        "currency": currencies,
        "txn_status": statuses,
        "txn_ts": txn_ts,
    })

    perm = rng.permutation(BASE_ROWS)
    idx_null_pm = perm[0:3_500]
    idx_null_ts = perm[3_500:6_500]
    idx_text_amt = perm[6_500:10_500]
    idx_neg_amt = perm[10_500:14_500]
    idx_bad_ts = perm[14_500:18_000]
    idx_future_ts = perm[18_000:21_000]
    idx_messy_case = perm[21_000:33_000]
    idx_bad_curr = perm[33_000:36_000]
    idx_orphan = perm[36_000:46_000]

    # 1. Null / blank values
    df.loc[idx_null_pm, "payment_method"] = ""
    df.loc[idx_null_ts, "txn_ts"] = "   "

    # 2. Text inside numeric field
    df.loc[idx_text_amt, "amount"] = rng.choice(["abc", "N/A", "zero", "error"], size=len(idx_text_amt))

    # 3. Negative or zero amount
    df.loc[idx_neg_amt, "amount"] = rng.choice(["-120.50", "0.00", "-0.01", "-999.00"], size=len(idx_neg_amt))

    # 4. Invalid / future timestamps
    df.loc[idx_bad_ts, "txn_ts"] = rng.choice(["not_a_timestamp", "2025-99-99 99:99:99", "invalid_ts"], size=len(idx_bad_ts))
    df.loc[idx_future_ts, "txn_ts"] = rng.choice(["2030-01-01 10:00:00", "2029-08-15 23:59:59"], size=len(idx_future_ts))

    # 5. Inconsistent case / whitespace (recoverable)
    df.loc[idx_messy_case, "payment_method"] = rng.choice([" card ", "bkash", "  PayPal ", "cod "], size=len(idx_messy_case))
    df.loc[idx_messy_case, "txn_status"] = rng.choice([" success ", "Failed", " pending  ", "refunded "], size=len(idx_messy_case))
    df.loc[idx_messy_case, "currency"] = rng.choice([" usd ", "eur", " gbp "], size=len(idx_messy_case))

    # Unsupported currencies (quarantined in Silver)
    df.loc[idx_bad_curr, "currency"] = rng.choice(["JPY", "CAD", "XYZ"], size=len(idx_bad_curr))

    # 7. Orphan transaction order_ids (order_ids that do not exist in orders.csv)
    df.loc[idx_orphan, "order_id"] = [f"ORD99{i:06d}" for i in range(len(idx_orphan))]

    # 6. Duplicate rows:
    exact_dups = df.iloc[perm[100_000:100_000 + EXACT_DUP_ROWS]].copy()
    key_dups = df.iloc[perm[105_000:105_000 + KEY_DUP_ROWS]].copy()
    key_dups["txn_status"] = "SUCCESS"
    key_dups["amount"] = "99.99"

    full_df = pd.concat([df, exact_dups, key_dups], ignore_index=True)
    full_df = full_df.iloc[rng.permutation(N_ROWS)].reset_index(drop=True)
    assert len(full_df) == N_ROWS, f"Expected {N_ROWS}, got {len(full_df)}"

    stats = [
        {"file": "transactions.csv", "type": "Null / blank payment_method", "field": "payment_method", "count": len(idx_null_pm), "pct": len(idx_null_pm) / N_ROWS * 100},
        {"file": "transactions.csv", "type": "Null / blank txn_ts", "field": "txn_ts", "count": len(idx_null_ts), "pct": len(idx_null_ts) / N_ROWS * 100},
        {"file": "transactions.csv", "type": "Text inside numeric field", "field": "amount", "count": len(idx_text_amt), "pct": len(idx_text_amt) / N_ROWS * 100},
        {"file": "transactions.csv", "type": "Negative or zero amount", "field": "amount", "count": len(idx_neg_amt), "pct": len(idx_neg_amt) / N_ROWS * 100},
        {"file": "transactions.csv", "type": "Malformed timestamp string", "field": "txn_ts", "count": len(idx_bad_ts), "pct": len(idx_bad_ts) / N_ROWS * 100},
        {"file": "transactions.csv", "type": "Future timestamp (> current_timestamp)", "field": "txn_ts", "count": len(idx_future_ts), "pct": len(idx_future_ts) / N_ROWS * 100},
        {"file": "transactions.csv", "type": "Inconsistent case / whitespace (recoverable)", "field": "payment_method, txn_status, currency", "count": len(idx_messy_case), "pct": len(idx_messy_case) / N_ROWS * 100},
        {"file": "transactions.csv", "type": "Unsupported currency code", "field": "currency", "count": len(idx_bad_curr), "pct": len(idx_bad_curr) / N_ROWS * 100},
        {"file": "transactions.csv", "type": "Orphan order_id (not in orders.csv)", "field": "order_id", "count": len(idx_orphan), "pct": len(idx_orphan) / N_ROWS * 100},
        {"file": "transactions.csv", "type": "Exact duplicate rows", "field": "txn_id (all columns identical)", "count": EXACT_DUP_ROWS, "pct": EXACT_DUP_ROWS / N_ROWS * 100},
        {"file": "transactions.csv", "type": "Duplicate business keys (modified payload)", "field": "txn_id", "count": KEY_DUP_ROWS, "pct": KEY_DUP_ROWS / N_ROWS * 100},
    ]
    return full_df, stats


def write_report(all_stats: list[dict], orders_bytes: int, txns_bytes: int) -> None:
    lines = [
        "# Dirty Data Inventory Report",
        "",
        f"- **Random Seed:** `{SEED}`",
        f"- **Orders File:** `orders.csv` — `1,000,000` data rows (`{orders_bytes:,}` bytes)",
        f"- **Transactions File:** `transactions.csv` — `1,000,000` data rows (`{txns_bytes:,}` bytes)",
        "",
        "## Injected Anomaly Breakdown",
        "",
        "| File | Dirty Category / Anomaly Type | Target Field(s) | Injected Count | % of 1,000,000 Rows |",
        "| :--- | :--- | :--- | ---: | ---: |",
    ]
    for s in all_stats:
        lines.append(f"| `{s['file']}` | {s['type']} | `{s['field']}` | {s['count']:,} | {s['pct']:.2f}% |")

    lines.extend([
        "",
        "## Why Injected Anomalies Remain a Small, Measured Fraction",
        "1. **Preserves Analytical Signal:** Keeping hard errors at ~3.8%–4.2% ensures ~95% of records pass into Silver and Gold so downstream BI charts reflect realistic seasonal trends, category splits, and customer rankings.",
        "2. **Deterministic Auditability:** Because exact counts are seeded and logged before upload, Silver quarantine and deduplication counts can be reconciled against known ground-truth injection numbers.",
    ])
    with open(REPORT_PATH, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print(f"Wrote dirty data report to {REPORT_PATH}")


if __name__ == "__main__":
    orders_df, orders_stats = generate_orders()
    txns_df, txns_stats = generate_transactions()

    orders_path = os.path.join(OUT_DIR, "orders.csv")
    txns_path = os.path.join(OUT_DIR, "transactions.csv")

    print(f"Saving {orders_path}...")
    orders_df.to_csv(orders_path, index=False, lineterminator="\n")
    print(f"Saving {txns_path}...")
    txns_df.to_csv(txns_path, index=False, lineterminator="\n")

    o_bytes = os.path.getsize(orders_path)
    t_bytes = os.path.getsize(txns_path)
    write_report(orders_stats + txns_stats, o_bytes, t_bytes)
    print(f"Done! orders.csv={o_bytes:,} bytes | transactions.csv={t_bytes:,} bytes")