#!/usr/bin/env bash
# Build st_engineering wheel and a Docker image for one Spark application.
#
# Layout:
#   applications/<name>/driver.py  — thin entrypoint; imports st_engineering.jobs.<module>
#   src/st_engineering/jobs/       — shared library code (one wheel for all apps)
#
# Usage:
#   ./build.sh [APP]
#   ./build.sh --list
#   SPARK_JOB_IMAGE=registry.example.com/foo:tag ./build.sh ingestion
#
# Defaults: APP=ingestion, image tag st-engineering-spark-<APP>:0.1.0
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

usage() {
  cat <<'EOF'
Build st_engineering wheel and a Docker image for one Spark application.

Layout:
  applications/<name>/driver.py  — thin entrypoint; imports st_engineering.jobs.<module>
  src/st_engineering/jobs/       — shared library code (one wheel for all apps)

Usage:
  ./build.sh [APP]
  ./build.sh --list
  SPARK_JOB_IMAGE=registry.example.com/foo:tag ./build.sh ingestion

Defaults: APP=ingestion, image tag st-engineering-spark-<APP>:0.1.0

Options:
  --list          Print Spark application names (directories under applications/ with driver.py)
  -h, --help      Show this help
EOF
}

list_apps() {
  local d
  for d in applications/*/; do
    [[ -d "$d" ]] || continue
    local name="${d#applications/}"
    name="${name%/}"
    [[ -f "applications/${name}/driver.py" ]] && printf '%s\n' "$name"
  done | sort -u
}

APP=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    --list)
      list_apps
      exit 0
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
    *)
      if [[ -n "${APP}" ]]; then
        echo "Only one application name allowed, got: ${APP} and $1" >&2
        exit 1
      fi
      APP="$1"
      shift
      break
      ;;
  esac
  shift
done
if [[ $# -gt 0 ]]; then
  echo "Unexpected arguments: $*" >&2
  exit 1
fi

APP="${APP:-ingestion}"
DRIVER="applications/${APP}/driver.py"
if [[ ! -f "$DRIVER" ]]; then
  echo "No driver for application '${APP}' (${DRIVER} missing)." >&2
  echo "Known applications:" >&2
  list_apps | sed 's/^/  /' >&2 || true
  exit 1
fi

python3 -m pip install -q build wheel
rm -rf dist
python3 -m build --wheel
WHEEL=(dist/st_engineering-0.1.0-py3-none-any.whl)
[[ -f "${WHEEL[0]}" ]] || {
  echo "Expected wheel not found: dist/st_engineering-0.1.0-py3-none-any.whl" >&2
  exit 1
}

TAG="${SPARK_JOB_IMAGE:-st-engineering-spark-${APP}:0.1.0}"
docker build \
  --build-arg "SPARK_APP=${APP}" \
  -t "${TAG}" \
  -f docker/Dockerfile \
  .

echo "Built ${TAG} (Spark app: ${APP})."
echo "Set spec.image in your SparkApplication to this value; mainApplicationFile stays local:///opt/spark/work-dir/driver.py"
