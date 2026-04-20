from pyspark.sql import SparkSession
from iceberg.src import IcebergHandler

@click.command()
@click.option("--env", type=str, default="dev", help="Environment")
def main(env):
    spark = SparkSession.builder.appName("st-engineering") \
        .config("spark.jars.packages", "org.apache.iceberg:iceberg-spark-runtime-3.5_2.12:1.10.1") \
        .config("spark.sql.catalog.iceberg", "org.apache.iceberg.spark.SparkCatalog") \
        .config("spark.sql.catalog.iceberg.type", "hadoop") \
        .config("spark.sql.catalog.iceberg.warehouse", f"/opt/airflow/data/iceberg/warehouse/{env}") \
        .config("spark.sql.catalog.iceberg.catalog-type", "hadoop") \
        .getOrCreate()

    iceberg_handler = IcebergHandler(spark, env)
    iceberg_handler.initialize_all_default_iceberg_tables()

    spark.stop()