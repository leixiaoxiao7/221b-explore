#!/usr/bin/env bash
# Load the demo Redis cache from the v2.1 databases.
# DB 0: Business keys written by Go in production (case, graph, evidence, role, alert).
# DB 1: Agent keys (task status, session summary).
# Locks are not seeded; they exist only while a case is being processed.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

wait_ready() {
    local i
    for i in $(seq 1 30); do
        if docker exec b221-postgres pg_isready -U b221 >/dev/null 2>&1 \
            && docker exec 221b-agent-postgres pg_isready -U agent >/dev/null 2>&1 \
            && docker exec b221-redis redis-cli ping 2>/dev/null | grep -q PONG; then
            return 0
        fi
        sleep 2
    done
    echo "postgres or redis is not ready" >&2
    return 1
}

load_rows() {
    local redis_db="$1"
    local container="$2"
    local database="$3"
    local user="$4"
    local sql="$5"
    local key ttl b64 value
    while IFS=$'\t' read -r key ttl b64; do
        [[ -z "${key}" ]] && continue
        value="$(printf '%s' "$b64" | base64 -D)"
        if [[ "$ttl" == "0" ]]; then
            docker exec b221-redis redis-cli -n "$redis_db" SET "$key" "$value" >/dev/null
        else
            docker exec b221-redis redis-cli -n "$redis_db" SET "$key" "$value" EX "$ttl" >/dev/null
        fi
    done < <(docker exec "$container" psql -U "$user" -d "$database" -v ON_ERROR_STOP=1 -t -A -F $'\t' -c "$sql")
}

wait_ready

docker exec b221-redis redis-cli -n 0 FLUSHDB >/dev/null
docker exec b221-redis redis-cli -n 1 FLUSHDB >/dev/null

load_rows 0 b221-postgres 221b b221 "
SELECT 'case:' || case_id || ':basic',
       '3600',
       encode(convert_to(row_to_json(c)::text, 'UTF8'), 'base64')
FROM (
    SELECT case_id, tenant_id, state, priority, assigned_to,
           risk_suggestion, report_draft, external_case_ref, version
    FROM cases
) c
"

load_rows 0 b221-postgres 221b b221 "
SELECT 'case:' || case_id || ':graph:nodes',
       '3600',
       encode(convert_to(COALESCE(json_agg(row_to_json(n) ORDER BY n.node_id)::text, '[]'), 'UTF8'), 'base64')
FROM (
    SELECT case_id, node_id, kind, display_name, props
    FROM graph_nodes
) n
GROUP BY case_id
"

load_rows 0 b221-postgres 221b b221 "
SELECT 'case:' || case_id || ':graph:edges',
       '3600',
       encode(convert_to(COALESCE(json_agg(row_to_json(e) ORDER BY e.edge_id)::text, '[]'), 'UTF8'), 'base64')
FROM (
    SELECT case_id, edge_id, from_node_id, to_node_id, kind, props
    FROM graph_edges
) e
GROUP BY case_id
"

load_rows 0 b221-postgres 221b b221 "
SELECT 'case:' || case_id || ':evidences',
       '3600',
       encode(convert_to(COALESCE(json_agg(row_to_json(ev) ORDER BY ev.evidence_id)::text, '[]'), 'UTF8'), 'base64')
FROM (
    SELECT case_id, evidence_id, source, source_id, review_status, content
    FROM evidences
) ev
GROUP BY case_id
"

load_rows 0 b221-postgres 221b b221 "
SELECT 'role:' || r.id::text || ':permissions',
       '0',
       encode(convert_to(json_build_object(
           'role_name', r.role_name,
           'tools', COALESCE(json_agg(p.tool_name ORDER BY p.tool_name) FILTER (WHERE p.tool_name IS NOT NULL), '[]'::json)
       )::text, 'UTF8'), 'base64')
FROM roles r
LEFT JOIN role_tool_permission p ON p.role_id = r.id
GROUP BY r.id, r.role_name
"

# alert:processed:{alert_id} is the Go consumer idempotency marker.
# Leave those keys unset so the Kafka alerts can still be consumed.

load_rows 0 b221-postgres 221b b221 "
SELECT 'evidence:' || evidence_id || ':external',
       '86400',
       encode(convert_to(content::text, 'UTF8'), 'base64')
FROM evidences
WHERE source IN ('bank_kyc_adapter', 'bank_account_adapter', 'bank_txn_adapter', 'radix_search')
"

load_rows 1 221b-agent-postgres 221b_agent agent "
SELECT 'task:' || task_id || ':status',
       '1800',
       encode(convert_to(status, 'UTF8'), 'base64')
FROM task_records
"

load_rows 1 221b-agent-postgres 221b_agent agent "
SELECT 'session:' || case_id || ':summary',
       '3600',
       encode(convert_to(json_build_object(
           'session_id', session_id,
           'status', status,
           'current_step', current_step,
           'steps_completed', steps_completed,
           'findings', findings
       )::text, 'UTF8'), 'base64')
FROM investigation_sessions
"

echo "Redis DB 0: $(docker exec b221-redis redis-cli -n 0 DBSIZE | tr -d '\r') keys"
echo "Redis DB 1: $(docker exec b221-redis redis-cli -n 1 DBSIZE | tr -d '\r') keys"
