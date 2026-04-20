"""
Submit st_engineering PySpark ingestion (wheel baked into Spark image — see spark-app/build.sh ingestion).

Requires Kubernetes connection `kubernetes_default`, Spark Operator, and image `st-engineering-spark-ingestion:0.1.0`
available to the cluster (load local image into kind/minikube or push to a registry).
"""

from __future__ import annotations

import pendulum
from airflow import DAG
from airflow.providers.cncf.kubernetes.operators.spark_kubernetes import SparkKubernetesOperator

with DAG(
    dag_id="ingestion_pipeline",
    start_date=pendulum.datetime(2024, 1, 1, tz="UTC"),
    schedule=None,
    catchup=False,
    tags=["spark", "kubernetes", "st_engineering"],
) as dag:
    iceberg_initialization_task = SparkKubernetesOperator(
        task_id="iceberg-initialization",
        namespace="spark-apps",
        application_file="sparkapplication_iceberg_initialization.yaml",
        kubernetes_conn_id="kubernetes_default",
        do_xcom_push=False,
    )
    ingestion_task = SparkKubernetesOperator(
        task_id="ingestion",
        namespace="spark-apps",
        application_file="sparkapplication_ingestion.yaml",
        kubernetes_conn_id="kubernetes_default",
        do_xcom_push=False,
    )
    read_iceberg_task = SparkKubernetesOperator(
        task_id="read_iceberg",
        namespace="spark-apps",
        application_file="sparkapplication_read_iceberg.yaml",
        kubernetes_conn_id="spark-k8s",
        do_xcom_push=False,
    )
    iceberg_initialization_task >> ingestion_task >> read_iceberg_task
