#!/usr/bin/env bash
# Check the v2.1 Agent database and Redis DB 1.

set -euo pipefail

expected_tables="checkpoints conversations entity_merge_suggestions generated_graph_snapshots investigation_sessions task_records"

if ! docker exec 221b-agent-postgres pg_isready -U agent >/dev/null 2>&1; then
    echo "Agent PostgreSQL is not running" >&2
    exit 1
fi

actual="$(docker exec 221b-agent-postgres psql -U agent -d 221b_agent -t -A -c \
    "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE' ORDER BY 1")"
actual_one_line="$(printf '%s' "$actual" | tr '\n' ' ' | sed 's/ *$//')"
if [[ "$actual_one_line" != "$expected_tables" ]]; then
    echo "Agent tables mismatch" >&2
    echo "expected: $expected_tables" >&2
    echo "actual:   $actual_one_line" >&2
    exit 1
fi

session_count="$(docker exec 221b-agent-postgres psql -U agent -d 221b_agent -t -A -c \
    "SELECT COUNT(*) FROM investigation_sessions")"
if [[ "$session_count" != "13" ]]; then
    echo "expected 13 investigation sessions, got ${session_count}" >&2
    exit 1
fi

docker exec 221b-agent-postgres psql -U agent -d 221b_agent -c \
    "SELECT suggestion_id, case_id, merged_display_name, review_status FROM entity_merge_suggestions;"

if ! docker exec b221-redis redis-cli -n 1 EXISTS task:task-hk-004-001:status | grep -q '^1$'; then
    echo "Redis DB 1 is missing task:task-hk-004-001:status" >&2
    exit 1
fi

echo "Agent DB ok: 6 tables, 13 sessions, Redis DB 1 has task:task-hk-004-001:status"
