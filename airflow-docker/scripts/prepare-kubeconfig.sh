#!/usr/bin/env bash
# Build or copy a kubeconfig file for Airflow-in-Docker (mounted at /opt/airflow/.kube/config).
#
# Prerequisites: kubectl works on the host (cluster running, context selected).
#
# Usage:
#   ./prepare-kubeconfig.sh detect
#   ./prepare-kubeconfig.sh copy [OUTFILE]
#   ./prepare-kubeconfig.sh copy [OUTFILE] --patch-docker
#   ./prepare-kubeconfig.sh from-sa [OUTFILE]   # uses SA airflow-docker in spark-apps (apply rbac first)
#   ./prepare-kubeconfig.sh patch-docker [FILE] # rewrite API server for containers (see below)
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AIRFLOW_DOCKER="$(cd "${SCRIPT_DIR}/.." && pwd)"
DEFAULT_OUT="${AIRFLOW_DOCKER}/kube/config"
SA_NAMESPACE="${KUBE_SA_NAMESPACE:-spark-apps}"
SA_NAME="${KUBE_SA_NAME:-airflow-docker}"

die() {
  echo "$*" >&2
  exit 1
}

need_kubectl() {
  command -v kubectl >/dev/null 2>&1 || die "kubectl not found. Install: https://kubernetes.io/docs/tasks/tools/"
}

cmd_detect() {
  need_kubectl
  echo "Kubeconfig path: ${KUBECONFIG:-$HOME/.kube/config}"
  echo "Current context: $(kubectl config current-context 2>/dev/null || echo '<none>')"
  if kubectl cluster-info &>/dev/null; then
    echo "Cluster: OK (kubectl cluster-info)"
    kubectl config view --minify -o jsonpath='API server: {.clusters[0].cluster.server}{"\n"}' 2>/dev/null || true
  else
    echo "Cluster: NOT reachable — start your cluster (Docker Desktop K8s, minikube, kind, …) and retry."
    exit 1
  fi
}

cmd_copy() {
  need_kubectl
  local out="${1:-$DEFAULT_OUT}"
  shift || true
  local patch=false
  if [[ "${1:-}" == "--patch-docker" ]]; then
    patch=true
  fi
  local src="${KUBECONFIG:-$HOME/.kube/config}"
  [[ -f "$src" ]] || die "No kubeconfig at $src — run a cluster and ensure kubectl works (try: kubectl get ns)."
  mkdir -p "$(dirname "$out")"
  cp -f "$src" "$out"
  echo "Copied $src -> $out"
  if [[ "$patch" == true ]]; then
    cmd_patch_docker "$out"
  else
    echo "If Airflow in Docker cannot reach the API (e.g. server is https://127.0.0.1:...), run:"
    echo "  $0 patch-docker $out"
  fi
}

# Replace localhost API URLs so processes *inside* Docker can reach the host's kube-apiserver.
cmd_patch_docker() {
  local f="${1:-$DEFAULT_OUT}"
  [[ -f "$f" ]] || die "File not found: $f"
  if grep -q 'https://127.0.0.1:' "$f" || grep -q 'https://localhost:' "$f"; then
    # macOS / Windows Docker Desktop
    sed -i.bak -e 's|https://127.0.0.1:|https://host.docker.internal:|g' -e 's|https://localhost:|https://host.docker.internal:|g' "$f"
    rm -f "${f}.bak" 2>/dev/null || true
    echo "Patched server URL(s) to use host.docker.internal in: $f"
    echo "If it still fails, set server: manually to your LAN IP or cloud endpoint."
  else
    echo "No 127.0.0.1/localhost API URL found in $f — nothing to patch (often OK for Docker Desktop Kubernetes)."
  fi
}

cmd_from_sa() {
  need_kubectl
  kubectl cluster-info &>/dev/null || die "Cannot reach cluster. Fix kubectl first: $0 detect"
  local out="${1:-$DEFAULT_OUT}"
  if ! kubectl get sa "$SA_NAME" -n "$SA_NAMESPACE" &>/dev/null; then
    die "ServiceAccount $SA_NAME not found in $SA_NAMESPACE. Apply: kubectl apply -f spark-k8s/manifests/rbac-airflow-docker-kubeclient.yaml"
  fi

  local token
  if token=$(kubectl create token "$SA_NAME" -n "$SA_NAMESPACE" --duration=8760h 2>/dev/null); then
    :
  else
    die "kubectl create token failed (need Kubernetes 1.24+). Use: $0 copy"
  fi

  local server
  server=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')
  [[ -n "$server" ]] || die "Could not read API server from current kubectl context."

  local tmp
  tmp="$(mktemp)"
  local cluster_name="airflow-from-docker"
  local user_name="sa-${SA_NAME}"

  kubectl --kubeconfig="$tmp" config set-cluster "$cluster_name" --server="$server" >/dev/null

  local ca_data ca_file
  ca_data=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' 2>/dev/null || true)
  ca_file=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.certificate-authority}' 2>/dev/null || true)
  if [[ -n "$ca_data" ]]; then
    kubectl --kubeconfig="$tmp" config set-cluster "$cluster_name" --embed-certs=true \
      --certificate-authority-data="$ca_data" >/dev/null
  elif [[ -n "$ca_file" && -f "$ca_file" ]]; then
    kubectl --kubeconfig="$tmp" config set-cluster "$cluster_name" --embed-certs=true \
      --certificate-authority="$ca_file" >/dev/null
  else
    echo "Warning: no CA in kubeconfig; if TLS fails, use $0 copy instead." >&2
  fi

  kubectl --kubeconfig="$tmp" config set-credentials "$user_name" --token="$token" >/dev/null
  kubectl --kubeconfig="$tmp" config set-context "ctx-${SA_NAME}" --cluster="$cluster_name" --user="$user_name" --namespace="$SA_NAMESPACE" >/dev/null
  kubectl --kubeconfig="$tmp" config use-context "ctx-${SA_NAME}" >/dev/null

  mkdir -p "$(dirname "$out")"
  cp -f "$tmp" "$out"
  rm -f "$tmp"
  chmod 600 "$out" || true
  echo "Wrote token-based kubeconfig: $out (identity: $SA_NAMESPACE/$SA_NAME)"
  echo "If tasks in Docker cannot reach the API, run: $0 patch-docker $out"
}

usage() {
  sed -n '1,20p' "$0" | tail -n +2
}

case "${1:-}" in
  detect) cmd_detect ;;
  copy) shift; cmd_copy "$@" ;;
  patch-docker) shift; cmd_patch_docker "${1:-$DEFAULT_OUT}" ;;
  from-sa) shift; cmd_from_sa "${1:-$DEFAULT_OUT}" ;;
  ""|-h|--help|help) usage ;;
  *)
    die "Unknown command: ${1:-}. Try: $0 --help"
    ;;
esac
