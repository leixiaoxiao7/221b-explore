#!/usr/bin/env bash
# Run 221b-ai-agent with env aligned to local Go (configs/config.yaml dev_secret).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT/221b-ai-agent"

export MCP_DELEGATION_TOKEN_SECRET="${MCP_DELEGATION_TOKEN_SECRET:-dev-only-change-me}"
export MCP_GATEWAY_URL="${MCP_GATEWAY_URL:-http://127.0.0.1:8100}"
export AGENT_DB_HOST="${AGENT_DB_HOST:-localhost}"
export AGENT_DB_PORT="${AGENT_DB_PORT:-5433}"
export AGENT_DB_NAME="${AGENT_DB_NAME:-221b_agent}"
export AGENT_DB_USER="${AGENT_DB_USER:-b221}"
export AGENT_DB_PASSWORD="${AGENT_DB_PASSWORD:-dev-password-change-me}"

exec .venv/bin/uvicorn agent:app --host 127.0.0.1 --port 7000