# Interview demo

This is a demo of the investigation service, not a production 221b deployment.

## 1. Database stack and rich data

```bash
# databases: b221-postgres (221b), b221-neo4j, b221-redis
cd deploy && docker compose up -d && cd ..

# inject 4 roles / 12 users / 30 cases / graph; also mirrors the graph into Neo4j
./scripts/seed-rich-data.sh
```

The seed is idempotent. It also rebuilds the RLS `tenant_isolation` policies so
the `supervisor` role gets a read-only cross-tenant view (`app.cross_tenant=1`,
set by Go only for that role; writes stay tenant-bound).

## 2. Start the backend and the whiteboard

```bash
# terminal 1
cd 221b-go
export B221_DEV_LOGIN=1
go run ./cmd/b221 -conf ./configs   # PG + Redis; Neo4j graph source auto-detects

# terminal 2
cd 221b-web
npm install
npm run dev
```

Open http://127.0.0.1:5173. Set `B221_NEO4J_ENABLED=0` to demo the pure PG path;
GetGraph then reads the `graph_nodes`/`graph_edges` tables.

## 3. Demo identities (match the seeded users)

| Persona | Role | What the audience sees |
|---|---|---|
| analyst_david | analyst (bank-hk-01) | 15 HK cases; investigate, trace funds, graph, search |
| mlro_frank | mlro (bank-hk-01) | same + approve review |
| hk_client_alice | external_client (bank-hk-01) | read-only 15 HK cases; no write buttons |
| supervisor_linda | supervisor | all 30 cases across the three tenants (read-only) |
| analyst_grace | analyst (bank-th-01) | only the 10 TH cases - tenant isolation |
| Ingest | ingestor | API alert-ingest identity; no case list (by design) |

## 4. Talking points while clicking

- Login page lists the four roles from the `roles` table; each one logs into the
  correct slice of data (RLS, not application filtering).
- Pick `case-hk-004`, open the `图` tab: the subgraph is served from Neo4j
  (`数据源：Neo4j 优先，PG graph 表兜底`). Stop the `b221-neo4j` container and the
  same graph still renders from PostgreSQL - the fallback story.
- `analyst_grace` cannot open `case-hk-004` (404) while `supervisor_linda` can:
  tenant isolation vs cross-tenant supervision.
- The event stream on the right replays the seeded `audit_events`.

Honest scope notes: no production LangGraph/NebulaGraph claims; the Python
service is a testable skeleton; the reproducible agent is `221b-go/cmd/agent-sim`.

## Compose

```bash
make demo
./scripts/demo.sh
```

`make demo` builds the Go image, the agent image, and the web image, and starts
the containers. The Go process reads PostgreSQL; it no longer uses an in-memory
store.
