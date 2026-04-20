"""
PySpark driver executed by Spark on Kubernetes (see SparkApplication mainApplicationFile).

Arguments (Spark passes after the script name): --env <name>
Optional env: ICEBERG_WAREHOUSE_BASE (default /tmp/iceberg/warehouse)
"""

from __future__ import annotations

import os
import sys
from typing import Any

from pyspark.sql import SparkSession, DataFrame, functions as F
from importlib import resources

from st_engineering.iceberg.handler import IcebergHandler

ICEBERG_VERSION = "1.10.1"
ICEBERG_JAR = f"/opt/spark/jars/iceberg-spark-runtime-3.5_2.12-{ICEBERG_VERSION}.jar"
ICEBERG_MAVEN = f"org.apache.iceberg:iceberg-spark-runtime-3.5_2.12:{ICEBERG_VERSION}"


def _iceberg_jars_config(builder: Any) -> Any:
    """Prefer baked-in JAR (K8s); fall back to Maven coords for local runs without the image."""
    if os.path.isfile(ICEBERG_JAR):
        return builder.config("spark.jars", ICEBERG_JAR)
    return builder.config("spark.jars.packages", ICEBERG_MAVEN)


def _parse_args(argv: list[str]) -> str:
    env = os.environ.get("JOB_ENV", "dev")
    if "--env" in argv:
        i = argv.index("--env")
        if i + 1 < len(argv):
            env = argv[i + 1]
    return env

def _read_data_sample_csv(spark: SparkSession, file_name: str) -> DataFrame:
    with resources.path("st_engineering.data_sample", file_name) as path:
        return spark.read.csv(str(path), header=True)

def _read_data_sample_json(spark: SparkSession, file_name: str) -> DataFrame:
    with resources.path("st_engineering.data_sample", file_name) as path:
        return spark.read.json(str(path))


def main() -> int:
    env = _parse_args(sys.argv)
    warehouse_base = os.environ.get("ICEBERG_WAREHOUSE_BASE", "/tmp/iceberg/warehouse")
    b = (
        SparkSession.builder.appName("st-engineering-ingestion")
        .config("spark.sql.extensions", "org.apache.iceberg.spark.extensions.IcebergSparkSessionExtensions")
        .config("spark.sql.catalog.iceberg_warehouse", "org.apache.iceberg.spark.SparkCatalog")
        .config("spark.sql.catalog.iceberg_warehouse.type", "hadoop")
        .config("spark.sql.catalog.iceberg_warehouse.warehouse", f"{warehouse_base}/{env}")
    )
    spark = _iceberg_jars_config(b).getOrCreate()

    try:
        handler = IcebergHandler(spark, env, warehouse_base)
        device_inventory_df = handler.query_iceberg_table("iceberg_warehouse", "device_inventory")
        interface_stats_df = handler.query_iceberg_table("iceberg_warehouse", "interface_stats")
        syslog_df = handler.query_iceberg_table("iceberg_warehouse", "syslog")
        print(device_inventory_df.show())
        print(interface_stats_df.show())
        print(syslog_df.show())
    finally:
        spark.stop()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
