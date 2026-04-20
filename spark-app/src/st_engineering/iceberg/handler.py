from __future__ import annotations

import re
from importlib import resources
from st_engineering.constants.table_mapping import DEFAULT_TABLES

import pyspark

class IcebergHandler:
    def __init__(self, spark: pyspark.sql.SparkSession, env: str, warehouse_base: str) -> None:
        self.spark = spark
        self.env = env
        self.warehouse_base = warehouse_base.rstrip("/")

    def get_ddl_script_path(self, table_name: str) -> str:
        return resources.files("st_engineering.iceberg").joinpath("scripts", "ddl", f"{table_name}.sql").read_text(encoding="utf-8")

    def drop_iceberg_table_if_exists(self, table_name: str, schema_name: str = "iceberg_warehouse") -> None:
        self.spark.sql(f"DROP TABLE IF EXISTS {schema_name}.{table_name}")

    def create_iceberg_table_if_not_exists(self, table_name: str, schema_name: str = "iceberg_warehouse") -> None:
        sql_script = self.get_ddl_script_path(table_name)
        sql_script = (
            sql_script.replace("__SCHEMA_NAME__", schema_name).replace("__TABLE_NAME__", table_name).replace("__ENV__", self.env)
        )
        for script in sql_script.split(";"):
            if script.strip() != "":
                self.spark.sql(script.strip())

    def initialize_all_default_iceberg_tables(self) -> None:
        for schema_name, table_names in DEFAULT_TABLES.items():
            for table in table_names:
                self.create_iceberg_table_if_not_exists(table, schema_name)

    def query_iceberg_table(self, schema_name: str, table_name: str) -> pyspark.sql.DataFrame:
        return self.spark.sql(f"SELECT * FROM {schema_name}.{table_name}")

    def query_iceberg_table_with_env(self, schema_name: str, table_name: str, env: str) -> pyspark.sql.DataFrame:
        return self.spark.sql(f"SELECT * FROM {schema_name}_{env}.{table_name}")
