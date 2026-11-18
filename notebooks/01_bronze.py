# Databricks notebook source
# ============================================================================
# 01_bronze.py: Lossless CSV Ingestion into Delta Bronze Tables
# Rules:
#   - All source columns ingested strictly as STRING (inferSchema = False)
#   - Audit columns: _ingested_at, _source_file, _batch_id, _row_hash, _row_id
#   - Idempotent batch loading: re-running replaces only the matching _batch_id
# ============================================================================

import os
from pyspark.sql import functions as F
from pyspark.sql.window import Window
from pyspark.sql.types import StructType, StructField, StringType

CATALOG = "workspace"
SCHEMA = "ecom_poc"
VOLUME_PATH = f"/Volumes/{CATALOG}/{SCHEMA}/raw_files"

spark.sql(f"USE CATALOG {CATALOG}")
spark.sql(f"USE SCHEMA {SCHEMA}")

ORDERS_SCHEMA = StructType([
    StructField("order_id", StringType(), True),
    StructField("customer_id", StringType(), True),
    StructField("order_date", StringType(), True),
    StructField("category", StringType(), True),
    StructField("quantity", StringType(), True),
    StructField("unit_price", StringType(), True),
    StructField("order_status", StringType(), True),
    StructField("country", StringType(), True),
])

TXNS_SCHEMA = StructType([
    StructField("txn_id", StringType(), True),
    StructField("order_id", StringType(), True),
    StructField("payment_method", StringType(), True),
    StructField("amount", StringType(), True),
    StructField("currency", StringType(), True),
    StructField("txn_status", StringType(), True),
    StructField("txn_ts", StringType(), True),
])


def ingest_to_bronze(file_name: str, target_table: str, explicit_schema: StructType) -> None:
    file_path = f"{VOLUME_PATH}/{file_name}"
    file_bytes = os.path.getsize(file_path)
    batch_id = f"batch_{file_name}_{file_bytes}"
    src_cols = [f.name for f in explicit_schema.fields]

    raw_df = (
        spark.read
        .format("csv")
        .option("header", "true")
        .option("inferSchema", "false")
        .option("multiLine", "false")
        .schema(explicit_schema)
        .load(file_path)
        .select(*src_cols, F.col("_metadata.file_path").alias("_source_file"), F.col("_metadata.file_block_start").alias("_block_start"))
    )

    row_hash_expr = F.sha2(
        F.concat_ws("||", *[F.coalesce(F.col(c), F.lit("<NULL>")) for c in src_cols]),
        256
    )

    temp_df = (
        raw_df
        .withColumn("_ingested_at", F.current_timestamp())
        .withColumn("_batch_id", F.lit(batch_id))
        .withColumn("_row_hash", row_hash_expr)
        .withColumn("_tmp_mono_id", F.monotonically_increasing_id())
    )

    w_row = Window.orderBy("_block_start", "_tmp_mono_id")
    bronze_df = (
        temp_df
        .withColumn("_row_id", F.row_number().over(w_row).cast("bigint"))
        .drop("_block_start", "_tmp_mono_id")
    )

    full_table_name = f"{CATALOG}.{SCHEMA}.{target_table}"

    if spark.catalog.tableExists(full_table_name):
         (
            bronze_df.write
            .format("delta")
            .mode("overwrite")
            .option("replaceWhere", f"_batch_id = '{batch_id}'")
            .saveAsTable(full_table_name)
        )
    else:
        (
            bronze_df.write
            .format("delta")
            .mode("overwrite")
            .saveAsTable(full_table_name)
        )

    print(f"Loaded {full_table_name} (batch_id={batch_id}) -> {spark.table(full_table_name).count():,} rows")


# Run ingestion for both files
ingest_to_bronze("orders.csv", "bronze_orders", ORDERS_SCHEMA)
ingest_to_bronze("transactions.csv", "bronze_transactions", TXNS_SCHEMA)

# Re-run immediately to prove idempotency (row count must remain 1,000,000!)
ingest_to_bronze("orders.csv", "bronze_orders", ORDERS_SCHEMA)
ingest_to_bronze("transactions.csv", "bronze_transactions", TXNS_SCHEMA)

# Verification queries
display(spark.sql("""
SELECT 'orders' AS dataset, 1000000 AS source_csv_rows, COUNT(*) AS bronze_rows, COUNT(DISTINCT _row_id) AS unique_row_ids
FROM workspace.ecom_poc.bronze_orders
UNION ALL
SELECT 'transactions' AS dataset, 1000000 AS source_csv_rows, COUNT(*) AS bronze_rows, COUNT(DISTINCT _row_id) AS unique_row_ids
FROM workspace.ecom_poc.bronze_transactions
"""))

display(spark.sql("DESCRIBE TABLE workspace.ecom_poc.bronze_orders"))
display(spark.sql("SELECT * FROM workspace.ecom_poc.bronze_orders LIMIT 10"))