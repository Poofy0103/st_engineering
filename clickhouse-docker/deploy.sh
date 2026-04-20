#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

if [[ ! -f .env ]]; then
  echo "Missing .env — copy .env.example to .env and set CLICKHOUSE_PASSWORD." >&2
  exit 1
fi

# shellcheck source=/dev/null
set -a
source .env
set +a

usage() {
  cat <<'EOF'
Usage: ./deploy.sh <command>

  up        Build/pull and start in detached mode
  down      Stop and remove containers (volumes kept)
  restart   Restart the stack
  logs      Follow service logs (Ctrl+C to exit)
  status    Show container and health status
  shell     Open clickhouse-client inside the container
  ping      HTTP ping against local mapped port

Environment: run from clickhouse-docker/ with .env present.
EOF
}

cmd="${1:-}"

case "$cmd" in
  up)
    docker compose up -d
    echo "ClickHouse: http://127.0.0.1:${CLICKHOUSE_HTTP_PORT:-8123}  native ${CLICKHOUSE_NATIVE_PORT:-9000}"
    ;;
  down)
    docker compose down
    ;;
  restart)
    docker compose restart
    ;;
  logs)
    docker compose logs -f --tail=200
    ;;
  status)
    docker compose ps -a
    ;;
  shell)
    docker compose exec clickhouse clickhouse-client \
      --user "${CLICKHOUSE_USER:-default}" \
      --password "${CLICKHOUSE_PASSWORD}" \
      --database "${CLICKHOUSE_DB:-default}"
    ;;
  ping)
    curl -fsS "http://127.0.0.1:${CLICKHOUSE_HTTP_PORT:-8123}/ping" && echo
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
