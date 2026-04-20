"""
Submit a Spark Pi job via Spark Operator (dynamic executors in sparkConf).

Requires:
  - apache-airflow-providers-cncf-kubernetes (in your Airflow image)
  - Connection `kubernetes_default`: kubeconfig mounted in Docker (see airflow-docker/.env.example)
  - Cluster: RBAC for that kubeconfig identity — spark-k8s/manifests/rbac-airflow-docker-kubeclient.yaml
  - Copy this file + sparkapplication_spark_pi.yaml into your Airflow dags/ folder
"""

from __future__ import annotations

import pendulum
from airflow import DAG
from airflow.providers.cncf.kubernetes.operators.spark_kubernetes import SparkKubernetesOperator

with DAG(
    dag_id="spark_pi_k8s_dynamic",
    start_date=pendulum.datetime(2024, 1, 1, tz="UTC"),
    schedule=None,
    catchup=False,
    tags=["spark", "kubernetes"],
) as dag:
    SparkKubernetesOperator(
        task_id="spark_pi",
        namespace="spark-apps",
        application_file="sparkapplication_spark_pi.yaml",
        kubernetes_conn_id="kubernetes_default",
        do_xcom_push=False,
    )
