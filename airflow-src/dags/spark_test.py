"""
Submit a Spark Pi job via Spark Operator (dynamic executors in sparkConf).

Requires:
  - apache-airflow-providers-cncf-kubernetes (in your Airflow image)
  - Connection `kubernetes_default`: kubeconfig mounted in Docker (see airflow-docker/.env.example)
  - Cluster: RBAC for that kubeconfig identity — spark-k8s/manifests/rbac-airflow-docker-kubeclient.yaml
  - Put this file and sparkapplication_spark_pi.yaml in airflow-docker/dags/ (compose mounts that to /opt/airflow/dags).
    Or set AIRFLOW_PROJ_DIR=../airflow-src so ../airflow-src/dags is used instead.
"""

from __future__ import annotations

import pendulum
from airflow import DAG
from airflow.providers.cncf.kubernetes.operators.spark_kubernetes import SparkKubernetesOperator

with DAG(
    dag_id="read_iceberg",
    start_date=pendulum.datetime(2024, 1, 1, tz="UTC"),
    schedule=None,
    catchup=False,
    tags=["spark", "kubernetes"],
) as dag:
    # Must be a name under the DAGs folder (Jinja loads from /opt/airflow/dags), not an absolute path.
    # Keep sparkapplication_spark_pi.yaml beside this DAG in the same directory that compose mounts.
    SparkKubernetesOperator(
        task_id="read_iceberg",
        namespace="spark-apps",
        application_file="sparkapplication_read_iceberg.yaml",
        kubernetes_conn_id="spark-k8s",
        do_xcom_push=False,
    )
