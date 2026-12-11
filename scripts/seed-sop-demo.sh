#!/usr/bin/env bash
# MCP + SOP demo seed: Business graph patch (case-hk-012) + Agent sop_templates + optional Neo4j sync.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

BUSINESS_CONTAINER="${BUSINESS_CONTAINER:-b221-postgres}"
BUSINESS_USER="${BUSINESS_USER:-b221}"
BUSINESS_DB="${BUSINESS_DB:-221b}"

AGENT_CONTAINER="${AGENT_CONTAINER:-221b-agent-postgres}"
AGENT_USER="${AGENT_USER:-b221}"
AGENT_DB="${AGENT_DB:-221b_agent}"

NEO4J_CONTAINER="${NEO4J_CONTAINER:-b221-neo4j}"
NEO4J_USER="${NEO4J_USER:-neo4j}"
NEO4J_PASSWORD="${NEO4J_PASSWORD:-dev-password}"

require_container() {
    local name="$1"
    if ! docker ps --format '{{.Names}}' | grep -qx "$name"; then
        echo "Container $name is not running. Try: make start-all" >&2
        exit 1
    fi
}

require_container "$BUSINESS_CONTAINER"
require_container "$AGENT_CONTAINER"

echo "=== 1/3 Business DB: case-hk-012 MCP graph patch ==="
docker exec -i "$BUSINESS_CONTAINER" psql -U "$BUSINESS_USER" -d "$BUSINESS_DB" \
    -v ON_ERROR_STOP=1 < "$ROOT/deploy/db/sop-mcp-case-hk-012.sql"

if docker ps --format '{{.Names}}' | grep -qx "$NEO4J_CONTAINER"; then
    echo "=== 2/3 Neo4j: refresh case-hk-012 subgraph ==="
    docker exec -e LANG=C.UTF-8 "$NEO4J_CONTAINER" cypher-shell -u "$NEO4J_USER" -p "$NEO4J_PASSWORD" \
        "MATCH (n {case_id: 'case-hk-012'}) DETACH DELETE n"

    GEN_SQL=$(mktemp)
    cat > "$GEN_SQL" <<'EONGEN'
SELECT format(
    'MERGE (n:%s {id: %L}) SET n.case_id = %L, n.tenant_id = %L, n.kind = %L, n.display_name = %L SET n += apoc.convert.fromJsonMap(''%s'');',
    CASE kind WHEN 'subject' THEN 'Subject' WHEN 'account' THEN 'Account' ELSE 'Node' END,
    node_id, case_id, tenant_id, kind, display_name, COALESCE(props::text, '{}')
) FROM graph_nodes WHERE case_id = 'case-hk-012' ORDER BY node_id;
EONGEN
    docker exec -i "$BUSINESS_CONTAINER" psql -U "$BUSINESS_USER" -d "$BUSINESS_DB" -At -f - < "$GEN_SQL" \
        | docker exec -i -e LANG=C.UTF-8 "$NEO4J_CONTAINER" cypher-shell -u "$NEO4J_USER" -p "$NEO4J_PASSWORD" --format plain

    cat > "$GEN_SQL" <<'EOEGEN'
SELECT CASE kind
    WHEN 'owns' THEN format(
        'MATCH (s:Subject {id: %L}), (a:Account {id: %L}) MERGE (s)-[r:OWNS {id: %L}]->(a) SET r.kind = ''owns'' SET r += apoc.convert.fromJsonMap(''%s'');',
        from_node_id, to_node_id, edge_id, COALESCE(props::text, '{}'))
    WHEN 'transacted' THEN format(
        'MATCH (a:Account {id: %L}), (b:Account {id: %L}) MERGE (a)-[r:TRANSACTED {id: %L}]->(b) SET r.kind = ''transacted'' SET r += apoc.convert.fromJsonMap(''%s'');',
        from_node_id, to_node_id, edge_id, COALESCE(props::text, '{}'))
    ELSE format(
        'MATCH (x {id: %L}), (y {id: %L}) MERGE (x)-[r:RELATED {id: %L}]->(y) SET r.kind = %L SET r += apoc.convert.fromJsonMap(''%s'');',
        from_node_id, to_node_id, edge_id, kind, COALESCE(props::text, '{}'))
END FROM graph_edges WHERE case_id = 'case-hk-012' ORDER BY edge_id;
EOEGEN
    docker exec -i "$BUSINESS_CONTAINER" psql -U "$BUSINESS_USER" -d "$BUSINESS_DB" -At -f - < "$GEN_SQL" \
        | docker exec -i -e LANG=C.UTF-8 "$NEO4J_CONTAINER" cypher-shell -u "$NEO4J_USER" -p "$NEO4J_PASSWORD" --format plain
    rm "$GEN_SQL"
else
    echo "=== 2/3 Neo4j: skipped (container not running; Go falls back to PG) ==="
fi

echo "=== 3/3 Agent DB: alembic + sop_templates seed ==="
if [[ -x "$ROOT/221b-ai-agent/.venv/bin/alembic" ]]; then
    (
        cd "$ROOT/221b-ai-agent"
        export AGENT_DB_HOST=localhost AGENT_DB_PORT=5433 AGENT_DB_NAME=221b_agent
        export AGENT_DB_USER="$AGENT_USER" AGENT_DB_PASSWORD="${AGENT_DB_PASSWORD:-dev-password-change-me}"
        .venv/bin/alembic upgrade head
    )
else
    echo "  (skip alembic: 221b-ai-agent/.venv not found; run make setup-agent)" >&2
fi

docker exec -i "$AGENT_CONTAINER" psql -U "$AGENT_USER" -d "$AGENT_DB" -v ON_ERROR_STOP=1 \
    < "$ROOT/221b-ai-agent/deploy/db/agent-sop-seed.sql"

echo ""
echo "SOP demo seed complete."
echo "  case_id: case-hk-012"
echo "  sop_id:  sop-fund-trace-basic (domain aml-hk)"
echo "  params:  from_account=6220001, since/until=14d window, name=张伟 (radix sanction scan)"
echo ""
echo "Example:"
echo "  curl -s -X POST http://127.0.0.1:7000/sop/execute -H 'Content-Type: application/json' \\"
echo "    -d '{\"case_id\":\"case-hk-012\",\"sop_id\":\"sop-fund-trace-basic\",\"user_id\":\"analyst_david\",\"tenant\":\"bank-hk-01\","
echo "         \"params\":{\"name\":\"张伟\",\"from_account\":\"6220001\",\"since\":\"2024-06-01T00:00:00Z\",\"until\":\"2024-06-15T00:00:00Z\"}}'"