"""
PySpark driver executed by Spark on Kubernetes (see SparkApplication mainApplicationFile).

Arguments (Spark passes after the script name): --env <name>
Optional env: ICEBERG_WAREHOUSE_BASE (default /tmp/iceberg/warehouse)
"""

from __future__ import annotations

import os
import sys
from typing import Any
from time import sleep
from pyspark.sql import SparkSession, DataFrame, functions as F
from importlib import resources
import click
import base64
from st_engineering.iceberg.writers import IngestionWriter

ICEBERG_VERSION = "1.10.1"
ICEBERG_JAR = f"/opt/spark/jars/iceberg-spark-runtime-3.5_2.12-{ICEBERG_VERSION}.jar"
ICEBERG_MAVEN = f"org.apache.iceberg:iceberg-spark-runtime-3.5_2.12:{ICEBERG_VERSION}"


def _iceberg_jars_config(builder: Any) -> Any:
    """Prefer baked-in JAR (K8s); fall back to Maven coords for local runs without the image."""
    if os.path.isfile(ICEBERG_JAR):
        return builder.config("spark.jars", ICEBERG_JAR)
    return builder.config("spark.jars.packages", ICEBERG_MAVEN)

def _read_data_sample_csv(spark: SparkSession, file_name: str) -> DataFrame:
    with resources.path("st_engineering.data_sample", file_name) as path:
        return spark.read.option("mergeSchema", "true").csv(str(path), header=True)

def _read_data_sample_json(spark: SparkSession, file_name: str) -> DataFrame:
    with resources.path("st_engineering.data_sample", file_name) as path:
        return spark.read.option("mergeSchema", "true").json(str(path))


@click.command()
@click.option("--env", type=str, default="dev", help="Environment")
@click.option("--process-id", type=str, help="Airflow process ID")
def main(env: str,
         process_id: str = None) -> int:
    warehouse_base = os.environ.get("ICEBERG_WAREHOUSE_BASE", "/tmp/iceberg/warehouse")
    b = (
        SparkSession.builder.appName("st-engineering-ingestion")
        .config("spark.sql.extensions", "org.apache.iceberg.spark.extensions.IcebergSparkSessionExtensions")
        .config("spark.sql.catalog.iceberg_warehouse", "org.apache.iceberg.spark.SparkCatalog")
        .config("spark.sql.catalog.iceberg_warehouse.type", "hadoop")
        .config("spark.sql.catalog.iceberg_warehouse.warehouse", f"{warehouse_base}/{env}")
        .config("spark.sql.iceberg.check-ordering", "false")
    )
    spark = _iceberg_jars_config(b).getOrCreate()

    try:
        writer = IngestionWriter(spark, env, warehouse_base)
        device_inventory_df = _read_data_sample_csv(spark, "device_inventory*.csv") \
            .withColumn("created_date_time_utc", F.current_timestamp()) \
            .withColumn("updated_date_time_utc", F.current_timestamp()) \
            .withColumn("process_id", F.lit(process_id))
        interface_stats_df = _read_data_sample_csv(spark, "interface_stats*.csv") \
            .withColumn("ts", F.to_timestamp(F.col("ts"))) \
            .withColumn("util_in", F.col("util_in").cast("double")) \
            .withColumn("util_out", F.col("util_out").cast("double")) \
            .withColumn("admin_status", F.col("admin_status").cast("int")) \
            .withColumn("oper_status", F.col("oper_status").cast("int")) \
            .withColumn("created_date_time_utc", F.current_timestamp()) \
            .withColumn("updated_date_time_utc", F.current_timestamp()) \
            .withColumn("process_id", F.lit(process_id))
        syslog_df = _read_data_sample_json(spark, "syslogs*.jsonl") \
            .withColumn("ts", F.to_timestamp(F.col("ts"))) \
            .withColumn("severity", F.col("severity").cast("int")) \
            .withColumn("created_date_time_utc", F.current_timestamp()) \
            .withColumn("updated_date_time_utc", F.current_timestamp()) \
            .withColumn("process_id", F.lit(process_id))
        
        writer.append_to_iceberg_table("iceberg_warehouse", "device_inventory", device_inventory_df)
        writer.append_to_iceberg_table("iceberg_warehouse", "interface_stats", interface_stats_df)
        writer.append_to_iceberg_table("iceberg_warehouse", "syslog", syslog_df)


    finally:
        sleep(30)
        spark.stop()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
