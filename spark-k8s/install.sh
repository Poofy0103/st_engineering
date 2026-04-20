#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

RELEASE_NAME="${SPARK_OPERATOR_RELEASE:-spark-operator}"
OPERATOR_NS="${SPARK_OPERATOR_NAMESPACE:-spark-operator}"
HELM_REPO_URL="${SPARK_HELM_REPO:-https://kubeflow.github.io/spark-operator}"
AIRFLOW_NAMESPACE="${AIRFLOW_NAMESPACE:-airflow}"
AIRFLOW_SA="${AIRFLOW_K8S_SA:-airflow}"
# Helm --wait timeout (first pull of ghcr.io images can take several minutes on slow networks)
SPARK_HELM_TIMEOUT="${SPARK_HELM_TIMEOUT:-20m}"
# Set to false to skip --wait (install returns before pods are ready; use for debugging)
SPARK_HELM_WAIT="${SPARK_HELM_WAIT:-true}"

require_kube() {
  if ! command -v kubectl >/dev/null 2>&1; then
    echo "kubectl not found in PATH." >&2
    exit 1
  fi
  local ctx
  ctx="$(kubectl config current-context 2>/dev/null || true)"
  if ! kubectl cluster-info >/dev/null 2>&1; then
    cat >&2 <<EOF
Cannot reach the Kubernetes API server (kubectl cluster-info failed).
Current context: ${ctx:-<none>}

Typical causes:
  - No cluster running (kubeconfig points at e.g. https://localhost:6443 but nothing is listening).
  - Start one: enable Kubernetes in Docker Desktop, or run: minikube start | kind create cluster | colima start --kubernetes
  - Wrong context: kubectl config get-contexts && kubectl config use-context <name>
  - Remote cluster: VPN / fix server: in ~/.kube/config

Fix connectivity, then re-run: $0 install
EOF
    exit 1
  fi
}

usage() {
  cat <<'EOF'
Usage:
  ./install.sh install    Add Helm repo, apply namespaces, install/upgrade Spark Operator, apply Airflow RBAC
  ./install.sh uninstall  Helm uninstall only (CRDs may remain; see operator docs)

Requires: a reachable Kubernetes cluster (kubectl cluster-info must succeed).

Env:
  SPARK_OPERATOR_RELEASE   Helm release name (default: spark-operator)
  SPARK_OPERATOR_NAMESPACE Namespace for operator (default: spark-operator)
  AIRFLOW_NAMESPACE        Namespace where Airflow runs (default: airflow)
  AIRFLOW_K8S_SA           Airflow Kubernetes service account name (default: airflow)
  SPARK_HELM_TIMEOUT       Helm --wait timeout (default: 20m)
  SPARK_HELM_WAIT          If false, omit --wait (default: true)

EOF
}

helm_add() {
  helm repo add spark-operator "${HELM_REPO_URL}" 2>/dev/null || true
  helm repo update
}

spark_operator_debug_hint() {
  echo "" >&2
  echo "Spark Operator pods not ready yet. Check:" >&2
  echo "  kubectl get pods -n ${OPERATOR_NS} -o wide" >&2
  echo "  kubectl describe pod -n ${OPERATOR_NS} -l app.kubernetes.io/name=spark-operator" >&2
  echo "  kubectl get events -n ${OPERATOR_NS} --sort-by=.lastTimestamp | tail -25" >&2
  echo "Retry install, or wait and run: helm upgrade --install ... (see install.sh)" >&2
}

do_install() {
  require_kube
  kubectl apply -f manifests/namespaces.yaml
  helm_add
  local -a helm_wait_args=()
  if [[ "${SPARK_HELM_WAIT}" == "true" ]]; then
    helm_wait_args=(--wait --timeout "${SPARK_HELM_TIMEOUT}")
  fi
  if ! helm upgrade --install "${RELEASE_NAME}" spark-operator/spark-operator \
    --namespace "${OPERATOR_NS}" \
    --create-namespace \
    -f helm/spark-operator-values.yaml \
    "${helm_wait_args[@]}"; then
    spark_operator_debug_hint
    exit 1
  fi

  sed \
    -e "s/__AIRFLOW_NAMESPACE__/${AIRFLOW_NAMESPACE}/g" \
    -e "s/__AIRFLOW_SA__/${AIRFLOW_SA}/g" \
    manifests/rbac-airflow-spark-apps.yaml \
    | kubectl apply -f -

  echo "Spark Operator release=${RELEASE_NAME} namespace=${OPERATOR_NS}"
  echo "Job namespace=spark-apps — verify driver service account name matches examples:"
  echo "  kubectl get sa -n spark-apps"
  echo "Example job:"
  echo "  kubectl apply -f examples/spark-pi-dynamic-allocation.yaml"
  echo "Iceberg PVC (Retain storage — local dev: apply storageclass, pv, then pvc):"
  echo "  kubectl apply -f manifests/storageclass-iceberg-retain.yaml"
  echo "  kubectl apply -f manifests/pv-iceberg-warehouse-local.yaml"
  echo "  kubectl apply -f manifests/pvc-iceberg-warehouse.yaml"
}

do_uninstall() {
  helm uninstall "${RELEASE_NAME}" --namespace "${OPERATOR_NS}" || true
  echo "If removing CRDs too, follow: https://kubeflow.github.io/spark-operator/docs/quick-start-guide.html"
}

case "${1:-}" in
  install) do_install ;;
  uninstall) do_uninstall ;;
  ""|-h|--help|help) usage ;;
  *)
    echo "Unknown command: $1" >&2
    usage >&2
    exit 1
    ;;
esac
