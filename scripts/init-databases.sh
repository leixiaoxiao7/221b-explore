#!/usr/bin/env bash
# Demo stack from 中间件架构方案: two PostgreSQL databases and Redis.
# Kafka and RabbitMQ are not started.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if ! docker info >/dev/null 2>&1; then
    echo "Docker is not running" >&2
    exit 1
fi

echo "Starting Business PostgreSQL, Neo4j, and Redis..."
docker compose -f deploy/docker-compose.yaml up -d postgres neo4j redis

echo "Starting Agent PostgreSQL..."
docker compose -f 221b-ai-agent/deploy/docker-compose-agent.yaml up -d

"$ROOT/scripts/seed-redis-cache.sh"
"$ROOT/scripts/verify-business-db.sh"
"$ROOT/scripts/verify-agent-db.sh"

cat <<'EOF'

Demo databases are up.
Business DB: postgresql://b221:dev-password@127.0.0.1:5432/221b
Agent DB:    postgresql://agent:agent-password@127.0.0.1:5433/221b_agent
Redis DB 0:  redis://127.0.0.1:6379/0
Redis DB 1:  redis://127.0.0.1:6379/1

Kafka and RabbitMQ are not part of this demo. Alerts enter through the Go HTTP API, and investigation is a synchronous agent call.
EOF
