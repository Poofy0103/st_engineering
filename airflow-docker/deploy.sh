#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

if [[ ! -f .env ]]; then
  echo "Missing .env — copy .env.example to .env and set POSTGRES_PASSWORD, AIRFLOW_FERNET_KEY, and AIRFLOW__API_AUTH__JWT_SECRET." >&2
  exit 1
fi

# shellcheck source=/dev/null
set -a
source .env
set +a

mkdir -p dags logs plugins config

compose() {
  local -a args=( -f docker-compose.yml )
  if [[ -n "${KUBECONFIG_MOUNT:-}" ]]; then
    if [[ ! -e "${KUBECONFIG_MOUNT}" ]]; then
      echo "KUBECONFIG_MOUNT is set but path does not exist: ${KUBECONFIG_MOUNT}" >&2
      exit 1
    fi
    if [[ -d "${KUBECONFIG_MOUNT}" ]]; then
      echo "KUBECONFIG_MOUNT must be a kubeconfig file, not a directory." >&2
      echo "If you have kube/config/config, flatten: mv kube/config/config kube/config.tmp && rm -rf kube/config && mv kube/config.tmp kube/config" >&2
      exit 1
    fi
    args+=( -f docker-compose.kube.yml )
  elif [[ -n "${AIRFLOW_CONN_KUBERNETES_DEFAULT:-}" ]]; then
    echo "AIRFLOW_CONN_KUBERNETES_DEFAULT is set but KUBECONFIG_MOUNT is empty." >&2
    echo "Set KUBECONFIG_MOUNT in .env to the host path of your kubeconfig (e.g. \$HOME/.kube/config)." >&2
    exit 1
  fi
  docker compose "${args[@]}" "$@"
}

usage() {
  cat <<'EOF'
Usage: ./deploy.sh <command>

  up            Start PostgreSQL, run init/migrations once, then api-server, scheduler, dag-processor, triggerer
  down          Stop containers (postgres volume kept)
  down-clean    Stop and remove postgres volume (wipe metadata DB)
  restart       Restart all Airflow services (not postgres unless needed)
  logs          Follow logs (Ctrl+C to exit)
  status        Container status
  init-only     Run airflow-init only (migrations + admin user)
  cli -- ...    Run airflow CLI in scheduler container, e.g. ./deploy.sh cli -- dags list
  ui            Print UI URL

Kubernetes / Spark: in .env set KUBECONFIG_MOUNT to your kubeconfig file and
AIRFLOW_CONN_KUBERNETES_DEFAULT — deploy.sh merges docker-compose.kube.yml automatically.

Run from airflow-docker/ with .env present. First start may take 1–2 minutes.
EOF
}

cmd="${1:-}"
shift || true

case "$cmd" in
  up)
    compose up -d
    echo "Airflow UI: http://127.0.0.1:${AIRFLOW_WEBSERVER_PORT:-8080}  (user/password from _AIRFLOW_WWW_USER_* in .env)"
    ;;
  down)
    compose down
    ;;
  down-clean)
    compose down -v --remove-orphans
    ;;
  restart)
    compose restart airflow-apiserver airflow-scheduler airflow-dag-processor airflow-triggerer
    ;;
  logs)
    compose logs -f --tail=200
    ;;
  status)
    compose ps -a
    ;;
  init-only)
    compose up --abort-on-container-exit airflow-init
    ;;
  cli)
    compose exec airflow-scheduler airflow "$@"
    ;;
  ui)
    echo "http://127.0.0.1:${AIRFLOW_WEBSERVER_PORT:-8080}"
    ;;
  ""|-h|--help|help)
    usage
    ;;
  *)
    echo "Unknown command: $cmd" >&2
    usage >&2
    exit 1
    ;;
esac
