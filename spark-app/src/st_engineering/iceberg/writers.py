from __future__ import annotations

import re
import uuid
from importlib import resources

import pyspark

class IngestionWriter:
    def __init__(self, spark: pyspark.sql.SparkSession, env: str, warehouse_base: str) -> None:
        self.spark = spark
        self.env = env
        self.warehouse_base = warehouse_base.rstrip("/")

    def get_ingestion_script_path(self, table_name: str) -> str:
        return resources.files("st_engineering.iceberg").joinpath("scripts", "dml", f"upsert_{table_name}_ingestion.sql").read_text(encoding="utf-8")

    def append_to_iceberg_table(self, schema_name: str, table_name: str, df: pyspark.sql.DataFrame) -> None:
        df.writeTo(f"{schema_name}.{table_name}").option("mergeSchema", "true").append()

    def append_to_iceberg_table_with_env(self, schema_name: str, table_name: str, df: pyspark.sql.DataFrame, env: str) -> None:
        df.writeTo(f"{schema_name}_{env}.{table_name}").option("mergeSchema", "true").append()
    
    def merge_into_iceberg_table(self, schema_name: str, table_name: str) -> None:
        sql_script = self.get_ingestion_script_path(table_name)
        sql_script = (
            sql_script.replace("__SCHEMA_NAME__", schema_name).replace("__TABLE_NAME__", table_name).replace("__ENV__", self.env).replace("__PROCESS_ID__", str(uuid.uuid4()))
        )
        self.spark.sql(sql_script)
