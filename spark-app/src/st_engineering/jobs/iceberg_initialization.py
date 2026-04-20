"""
PySpark driver executed by Spark on Kubernetes (see SparkApplication mainApplicationFile).

Arguments (Spark passes after the script name): --env <name>
Optional env: ICEBERG_WAREHOUSE_BASE (default /tmp/iceberg/warehouse)
"""

from __future__ import annotations

import os
from typing import Any
from pyspark.sql import SparkSession
import click

from st_engineering.iceberg.handler import IcebergHandler

ICEBERG_VERSION = "1.10.1"
ICEBERG_JAR = f"/opt/spark/jars/iceberg-spark-runtime-3.5_2.12-{ICEBERG_VERSION}.jar"
ICEBERG_MAVEN = f"org.apache.iceberg:iceberg-spark-runtime-3.5_2.12:{ICEBERG_VERSION}"


def _iceberg_jars_config(builder: Any) -> Any:
    """Prefer baked-in JAR (K8s); fall back to Maven coords for local runs without the image."""
    if os.path.isfile(ICEBERG_JAR):
        return builder.config("spark.jars", ICEBERG_JAR)
    return builder.config("spark.jars.packages", ICEBERG_MAVEN)


@click.command()
@click.option("--env", type=str, default="dev", help="Environment")
@click.option("--drop-tables", type=str, default="false", help="Drop tables")
def main(env: str,
         drop_tables: str) -> int:
    drop_tables = drop_tables.lower() == "true"
    warehouse_base = os.environ.get("ICEBERG_WAREHOUSE_BASE", "/tmp/iceberg/warehouse")
    b = (
        SparkSession.builder.appName("st-engineering-iceberg-initialization")
        .config("spark.sql.extensions", "org.apache.iceberg.spark.extensions.IcebergSparkSessionExtensions")
        .config("spark.sql.catalog.iceberg_warehouse", "org.apache.iceberg.spark.SparkCatalog")
        .config("spark.sql.catalog.iceberg_warehouse.type", "hadoop")
        .config("spark.sql.catalog.iceberg_warehouse.warehouse", f"{warehouse_base}/{env}")
    )
    spark = _iceberg_jars_config(b).getOrCreate()

    try:
        handler = IcebergHandler(spark, env, warehouse_base)
        if drop_tables:
            handler.drop_iceberg_table_if_exists("device_inventory")
            handler.drop_iceberg_table_if_exists("interface_stats")
            handler.drop_iceberg_table_if_exists("syslog")
        handler.initialize_all_default_iceberg_tables()
    finally:
        spark.stop()
    sub_folder_list = os.listdir(f"{warehouse_base}/{env}")
    print(f"After initialization, created iceberg tables in warehouse: {sub_folder_list}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
