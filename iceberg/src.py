import pyspark

class IcebergHandler:
    def __init__(self, spark: pyspark.sql.SparkSession, env: str):
        self.spark = spark
        self.env = env
        self.default_tables = {
            "iceberg_warehouse.sample": "sample.sql",
            "iceberg_warehouse.device_inventory": "device_inventory.sql",
            "iceberg_warehouse.interface_stats": "interface_stats.sql",
            "iceberg_warehouse.syslog": "syslog.sql"
        }
    
    def create_iceberg_table_if_not_exists(self, table_name: str, script_path: str):
        sql_script = open(f"iceberg/scripts/{script_path}", "r").read()
        self.spark.sql(sql_script.replace("__FULL_TABLE_NAME__", table_name) \
                                .replace("__ENV__", self.env) \
        )

    def initialize_all_default_iceberg_tables(self):
        for table_name, script_path in self.default_tables.items():
            self.create_iceberg_table_if_not_exists(table_name, script_path)