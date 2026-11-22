#!/usr/bin/env bash
# Check the v2.1 Business database and Redis DB 0.

set -euo pipefail

expected_tables="alerts audit_events bank_adapter_configs case_reviews cases evidences graph_edges graph_nodes orders radix_api_configs role_tool_permission roles tenants users"

if ! docker exec b221-postgres pg_isready -U b221 >/dev/null 2>&1; then
    echo "Business PostgreSQL is not running" >&2
    exit 1
fi

actual="$(docker exec b221-postgres psql -U b221 -d 221b -t -A -c \
    "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE' ORDER BY 1")"
actual_one_line="$(printf '%s' "$actual" | tr '\n' ' ' | sed 's/ *$//')"
if [[ "$actual_one_line" != "$expected_tables" ]]; then
    echo "Business tables mismatch" >&2
    echo "expected: $expected_tables" >&2
    echo "actual:   $actual_one_line" >&2
    exit 1
fi

case_count="$(docker exec b221-postgres psql -U b221 -d 221b -t -A -c "SELECT COUNT(*) FROM cases")"
if [[ "$case_count" != "30" ]]; then
    echo "expected 30 cases, got ${case_count}" >&2
    exit 1
fi

hk004="$(docker exec b221-postgres psql -U b221 -d 221b -t -A -c \
    "SELECT case_id FROM cases WHERE case_id = 'case-hk-004'")"
if [[ "$hk004" != "case-hk-004" ]]; then
    echo "Business DB is missing case-hk-004" >&2
    exit 1
fi

docker exec b221-postgres psql -U b221 -d 221b -c \
    "SELECT state, COUNT(*) FROM cases GROUP BY state ORDER BY state;"

if ! docker exec b221-redis redis-cli -n 0 EXISTS case:case-hk-004:basic | grep -q '^1$'; then
    echo "Redis DB 0 is missing case:case-hk-004:basic" >&2
    exit 1
fi

echo "Business DB ok: 14 tables, 30 cases, Redis DB 0 has case:case-hk-004:basic"
