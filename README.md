# st-engineering

Data-engineering assignment workspace: **Apache Iceberg** tables on a **Hadoop-catalog** warehouse, **PySpark** jobs packaged as Python wheels and run on **Kubernetes** via the **Spark Operator**, orchestrated from **Apache Airflow** (running in Docker) using **`SparkKubernetesOperator`**.

---

## What this repository contains

| Area | Purpose |
|------|---------|
| **`spark-app/`** | Main PySpark library (`st_engineering`), per-app Docker builds, Iceberg DDL/DML SQL, and sample CSV/JSONL data. |
| **`spark-k8s/`** | Helm-based **Spark Operator** install, namespaces, RBAC, **Iceberg warehouse** PV/PVC/StorageClass, example Spark apps, and **kind** cluster config to mount a host directory into every node. |
| **`airflow-src/dags/`** | Airflow DAGs and **`SparkApplication`** YAML manifests submitted to the cluster. |
| **`airflow-docker/`** | Airflow 3.x **Docker Compose** stack (PostgreSQL, LocalExecutor), custom image build, kubeconfig helpers for talking to the cluster from containers. |
| **`clickhouse-docker/`** | Optional ClickHouse stack (compose + deploy script). |
| **`iceberg/`** | Older/alternate Iceberg SQL snippets and helper (`src.py`)—the **canonical** table definitions live under `spark-app/src/st_engineering/iceberg/scripts/`. |
| **`jobs/`** | Legacy/local Spark driver example (`ingestion_driver.py`) pointing at a different catalog layout; primary path is **`spark-app/`**. |

Root **`pyproject.toml`** pulls **Airflow 3.2+**, the **Kubernetes provider**, **PySpark**, **dbt-clickhouse**, etc., for local tooling and IDE support. The Spark job runtime is defined in **`spark-app/pyproject.toml`** (wheel package `st-engineering`).

---

## Architecture (high level)

1. **Build** a wheel from `spark-app/src/st_engineering` and bake it into an image based on **`apache/spark:3.5.4-java17-python3`** with the **Iceberg Spark runtime JAR** (`iceberg-spark-runtime-3.5_2.12`, version **1.10.1**) downloaded at image build time (`spark-app/docker/Dockerfile`).
2. **Catalog**: Spark session registers **`iceberg_warehouse`** as a **`SparkCatalog`** with **`type=hadoop`** and warehouse path **`${ICEBERG_WAREHOUSE_BASE:-/tmp/iceberg/warehouse}/${env}`** (typically `env=dev`).
3. **Kubernetes**: **`SparkApplication`** CRs set `mainApplicationFile: local:///opt/spark/work-dir/driver.py`, mount a **PersistentVolumeClaim** for the warehouse at **`/tmp/iceberg/warehouse`**, and set **`ICEBERG_WAREHOUSE_BASE=/tmp/iceberg/warehouse`** on driver and executors.
4. **Airflow** (Docker) uses a Kubernetes connection (e.g. `kubernetes_default` or `spark-k8s`) to create/update **`SparkApplication`** objects in namespace **`spark-apps`**.

---

## Iceberg tables and jobs

Default tables (see `st_engineering/constants/table_mapping.py`): **`device_inventory`**, **`interface_stats`**, **`syslog`**.

- **DDL**: `spark-app/src/st_engineering/iceberg/scripts/ddl/*.sql` — partitioned Iceberg tables (hour / bucket / day transforms where applicable), ZSTD Parquet, optional object-storage-style layout on some tables.
- **Ingestion**: `st_engineering/jobs/ingestion.py` reads packaged samples (`data_sample/device_inventory*.csv`, `interface_stats*.csv`, `syslogs*.jsonl`), adds timestamps/process id, and **`append()`**s into Iceberg via `IngestionWriter.append_to_iceberg_table` (with `mergeSchema` where needed). Older **`merge_into_iceberg_table`** / staged MERGE SQL still exists in `writers.py` for DML scripts under `iceberg/scripts/dml/`.
- **Initialization**: `st_engineering/jobs/iceberg_initialization.py` can optionally drop tables (`--drop-tables true`) and recreates all default tables via `IcebergHandler.initialize_all_default_iceberg_tables()`.
- **Read smoke test**: `st_engineering/jobs/read_iceberg.py` runs `SELECT *` on the three tables for validation.

**Spark app images** are built per application directory: `spark-app/build.sh <app>` expects `spark-app/applications/<app>/driver.py` (thin entrypoint importing the job module). Default image tag pattern: **`st-engineering-spark-<app>:0.1.0`**.

At the time of writing, checked-in apps include **`ingestion`** and **`iceberg_initialization`** (plus a duplicate **`iceberg_initialization copy`** folder you may delete). DAGs such as **`sparkapplication_read_iceberg.yaml`** expect an image like **`st-engineering-spark-read_iceberg:0.1.0`**—add **`applications/read_iceberg/driver.py`** (same pattern as **`ingestion/driver.py`**, importing `st_engineering.jobs.read_iceberg`) and run **`./build.sh read_iceberg`** so the tag matches the YAML.

---

## Kubernetes and storage

### Spark Operator

- **`spark-k8s/install.sh install`** adds the Helm repo, applies **`spark-k8s/manifests/namespaces.yaml`**, installs the operator with **`spark-k8s/helm/spark-operator-values.yaml`** (watches **`spark-apps`**, webhook enabled), and applies **`rbac-airflow-spark-apps.yaml`** (templated Airflow SA access if configured).
- Spark jobs run in namespace **`spark-apps`** with a dedicated **ServiceAccount** (e.g. **`airflow-docker`**) referenced in **`SparkApplication`** `sparkConf` and pod specs.

### Iceberg warehouse PV/PVC

- **`spark-k8s/manifests/storageclass-iceberg-retain.yaml`**: manual provisioner, **Retain**, **`volumeBindingMode: Immediate`**.
- **`spark-k8s/manifests/pv-iceberg-warehouse-local.yaml`**: **hostPath** at **`/var/lib/st-engineering/iceberg-warehouse`** (node-local disk).
- **`spark-k8s/manifests/pvc-iceberg-warehouse.yaml`**: claim **`iceberg-warehouse`** in **`spark-apps`**.

**Important:** **hostPath is not shared across nodes.** If driver and executors schedule on **different** nodes, each node has its own empty or partial tree under the same mount path, while Iceberg metadata lists files as if one filesystem existed—this surfaces as **`java.io.FileNotFoundException`** on Parquet paths. Mitigations you used or should apply:

- Add **`spec.nodeAffinity`** on the **PersistentVolume** so the PVC is only consumed on **one** node whose hostname matches your cluster (e.g. `docker-desktop` on Docker Desktop, or `kind-worker` on kind), **or**
- Use **kind** with **`spark-k8s/kind/cluster-config-repo-iceberg-mount.yaml`**: extraMounts bind the **same** host folder into every node at e.g. **`/mnt/st-engineering-iceberg-warehouse`**, and point the PV **`hostPath.path`** there, **or**
- Use real shared storage (NFS, cloud disks with multi-attach, etc.) instead of raw hostPath.

### RBAC for Airflow (kubeconfig from Docker)

- **`spark-k8s/manifests/rbac-airflow-docker-kubeclient.yaml`**: **ServiceAccount** **`airflow-docker`** in **`spark-apps`** with permissions to manage **`SparkApplication`**, pods, logs, services, and **ConfigMaps** (as needed for your setup). You generate a long-lived token and merge it into **`airflow-docker/kube/config`** for connections such as **`AIRFLOW_CONN_KUBERNETES_DEFAULT`** (see **`airflow-docker/.env.example`** and **`airflow-docker/scripts/prepare-kubeconfig.sh`**).

---

## Airflow

- **`airflow-docker/docker-compose.yml`**: Airflow 3.2, Postgres, volumes for DAGs/logs/config/plugins and optional data/packages mounts.
- **DAGs** (under **`airflow-src/dags/`** when `AIRFLOW_PROJ_DIR` points there):
  - **`ingestion_pipeline.py`**: `iceberg-initialization` → `ingestion` → `read_iceberg` via **`SparkKubernetesOperator`**, using **`sparkapplication_*.yaml`** manifests beside the DAG.
  - **`spark_test.py`**: standalone **`read_iceberg`** DAG (separate `dag_id`) for quick tests.

**Note:** `ingestion_pipeline` uses **`kubernetes_default`** for the first two tasks and **`spark-k8s`** for `read_iceberg` in the current DAG—ensure both connections exist and point at the same cluster/namespace if that is intentional.

---

## Issues encountered and fixes (chronicle)

These items reflect work done while wiring the stack (local Docker / kind / Spark on K8s):

1. **Spark base image**: Use a published tag such as **`apache/spark:3.5.4-java17-python3`** (with Iceberg JAR added in your Dockerfile), rather than non-existent image names.
2. **Iceberg + Spark SQL**: Align **catalog name** (`iceberg_warehouse`), **partition transforms** (e.g. `hour()`, `bucket()`, `day()`), and table properties with the Spark/Iceberg versions in the image.
3. **Airflow → API server**: RBAC and kubeconfig so the client is not anonymous; **`spark.kubernetes.namespace`**, **`spark.kubernetes.authenticate.driver/executor.serviceAccountName`**, and correct **`kubernetes_conn_id`** on operators.
4. **PVC permissions**: Spark runs as UID **185**; initContainers in **`SparkApplication`** chown **`/tmp/iceberg/warehouse`** using the same job image (avoids blocked pulls from minimal images).
5. **`FileNotFoundException` on Parquet**: Explained by **hostPath + multi-node** scheduling and/or **metadata vs data** mismatch; address with **PV node affinity**, **shared mounts on kind**, or **re-init + re-ingest** after fixing storage.
6. **`interface_stats` MERGE**: The **`WHEN NOT MATCHED`** branch must insert **`ts`**, **`device_id`**, and **`interface_name`**—omitting them produced null partition keys (`device_id_bucket=null`, `ts_day=null`) and broken paths. Fixed in **`upsert_interface_stats_ingestion.sql`** (relevant if you use MERGE-based ingestion again).

---

## Quick start (checklist)

1. **Cluster**: kind / minikube / Docker Desktop Kubernetes — `kubectl cluster-info` works.
2. **Spark Operator**: `cd spark-k8s && ./install.sh install`.
3. **Storage**: apply StorageClass → PV → PVC; **set PV node affinity or kind extraMounts** for multi-node clusters.
4. **RBAC + kubeconfig**: apply `rbac-airflow-docker-kubeclient.yaml`, create token, configure **`airflow-docker/kube/config`** and Airflow connection extras.
5. **Build images**: `cd spark-app && ./build.sh ingestion` (and `./build.sh iceberg_initialization`, `./build.sh read_iceberg` when those `applications/<name>/driver.py` exist); load images into your cluster (`kind load docker-image ...`).
6. **Deploy DAGs + YAML**: ensure `sparkapplication_*.yaml` **`spec.image`** matches your tags; run DAGs from the Airflow UI.

---

## Optional components

- **`clickhouse-docker/`**: Run ClickHouse via compose for analytics or dbt targets (see root **`pyproject.toml`** for **dbt-clickhouse**).
- **`.devcontainer/`**, **`.vscode/`**: Editor/devcontainer settings for consistent environments.

---

## License / academic use

This repository is structured as a **student or assignment** codebase; adapt names, secrets, and cluster endpoints before any production use.
