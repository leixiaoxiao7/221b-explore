# 数据库连接信息（DBeaver / 客户端）

本机 Docker 端口映射到 `127.0.0.1`。下面是 **deploy 栈** 的开发口令，只给本机 demo。

当前占着这些端口的是 `deploy/docker-compose.yaml`：

| 服务 | 容器 | 镜像 | 主机端口 |
|------|------|------|----------|
| Business PostgreSQL | `b221-postgres` | `postgres:14`（实测 14.25） | 5432 |
| Neo4j | `b221-neo4j` | `neo4j:5.15-community` | 7474、7687 |
| Redis | `b221-redis` | `redis:7-alpine`（实测 7.4.12） | 6379 |
| Redpanda | `b221-redpanda` | `redpandadata/redpanda:latest` | 9092、9644 |

**Agent PostgreSQL**（独立 compose，与 Business DB 端口隔离）在 `221b-ai-agent/deploy/docker-compose-agent.yaml`：

| 服务 | 容器 | 镜像 | 主机端口 |
|------|------|------|----------|
| Agent PostgreSQL | `221b-agent-postgres` | `postgres:14` | 5433 |

2026-11-21 核对时：Postgres、Neo4j、Redis 为 Up / healthy；Redpanda 为 Exited (1)。Qdrant 是本机其它容器，不属于这份 compose。Agent DB 需单独在 `221b-ai-agent/deploy` 下启动，可与 Business 栈并行（5432 + 5433）。

---

## 一览

| 服务 | 容器名 | DBeaver 驱动 | 连接要点 | 本次状态 |
|------|--------|--------------|----------|----------|
| Business PostgreSQL | `b221-postgres` | PostgreSQL | `127.0.0.1:5432` / 库 `221b` / 用户 `b221` | 运行中 |
| Agent PostgreSQL | `221b-agent-postgres` | PostgreSQL | `127.0.0.1:5433` / 库 `221b_agent` / 用户 `agent` | 需单独启动 |
| Neo4j | `b221-neo4j` | Neo4j | `bolt://127.0.0.1:7687` / 库 `neo4j` | 运行中 |
| Redis | `b221-redis` | Redis | `127.0.0.1:6379`，无口令，DB `0` | 运行中，0 个 key |
| Redpanda | `b221-redpanda` | Apache Kafka | `127.0.0.1:9092`，PLAINTEXT | 已退出，连不上 |
| Qdrant | `qdrant` | 无官方驱动 | HTTP `6333` | 本机其它栈，若已起则可访问 |

---

## PostgreSQL — Business DB `b221-postgres`

| 字段       | 值                                       |
| -------- | --------------------------------------- |
| Host     | `127.0.0.1`                             |
| Port     | `5432`                                  |
| Database | `221b`                                  |
| Username | `b221`                                  |
| Password | `dev-password`                          |
| JDBC URL | `jdbc:postgresql://127.0.0.1:5432/221b` |

**DBeaver：** 新建连接 → PostgreSQL → 填上表字段 → Test Connection。`b221` 是该容器的超级用户，能看到全部租户的行。

库是 `deploy/db/schema.sql` 初始化的，种子来自 `deploy/db/seed.sql`。同一份 v2.1 脚本也在 `infra/db/postgres-schema.sql` 和 `infra/db/postgres-seed.sql`。`public` 里有 14 张表：

| 表 | 种子行数 |
|----|----------|
| `roles` | 3 |
| `role_tool_permission` | 18 |
| `tenants` | 2 |
| `users` | 3 |
| `cases` | 3 |
| `alerts` | 2 |
| `orders` | 2 |
| `evidences` | 2 |
| `graph_nodes` | 4 |
| `graph_edges` | 3 |
| `audit_events` | 2 |
| `bank_adapter_configs` | 2 |
| `radix_api_configs` | 1 |
| `case_reviews` | 0 |

案件列是 `state`（`pending` / `running` / `waiting_human` / `done`）。`audit_events` 只允许插入；更新和删除会被触发器拒绝。

**命令行：**

```bash
docker exec -it b221-postgres psql -U b221 -d 221b
```

**示例查询：**

```sql
SELECT case_id, tenant_id, state, priority
FROM cases
ORDER BY case_id;
```

现有三行：`case-demo-001`（pending）、`case-demo-002`（running）、`case-demo-003`（waiting_human）。

---

## PostgreSQL — Agent DB `221b-agent-postgres`

Python Agent 专属库，与 Business DB 分离；仅本机 demo 口令。

| 字段 | 值 |
|------|-----|
| Host | `127.0.0.1` |
| Port | `5433` |
| Database | `221b_agent` |
| Username | `agent` |
| Password | `agent-password` |
| JDBC URL | `jdbc:postgresql://127.0.0.1:5433/221b_agent` |

**DBeaver：** 新建连接 → PostgreSQL → 填上表字段 → Test Connection。可与 Business DB（`5432`）并存两条连接。

库由 `221b-ai-agent/deploy/db/agent-schema.sql` 初始化，种子来自同目录的 `agent-seed.sql`。`public` 里有 6 张表：

| 表 | 用途 | 种子行数 |
|----|------|----------|
| `checkpoints` | LangGraph 会话持久化（`thread_id` 对应 `case_id`） | 0 |
| `conversations` | 可查询的对话历史 | 0 |
| `task_records` | Agent 任务执行记录 | 1 |
| `investigation_sessions` | 调查会话汇总 | 1 |
| `entity_merge_suggestions` | 实体归并建议，人工确认后才改 Business 图 | 1 |
| `generated_graph_snapshots` | Agent 生成的图分析快照 | 0 |

**启动 Agent Database：**

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-ai-agent/deploy
docker compose -f docker-compose-agent.yaml up -d
```

**验证：**

```bash
docker exec 221b-agent-postgres psql -U agent -d 221b_agent -c "\dt"
```

**命令行：**

```bash
docker exec -it 221b-agent-postgres psql -U agent -d 221b_agent
```

**示例查询：**

```sql
SELECT table_name
FROM information_schema.tables
WHERE table_schema = 'public'
ORDER BY table_name;
```

**停止：**

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-ai-agent/deploy
docker compose -f docker-compose-agent.yaml down
```

表结构只在 `agent_pg_data` 卷第一次创建库时从 `agent-schema.sql` 装入；卷已有数据时再次 `up` 不会重跑该脚本。

---

## Neo4j — `b221-neo4j`

| 字段 | 值 |
|------|-----|
| Host | `127.0.0.1` |
| Bolt Port | `7687` |
| HTTP Port | `7474`（Browser） |
| Database | `neo4j` |
| Username | `neo4j` |
| Password | `dev-password` |
| URI (Bolt) | `bolt://127.0.0.1:7687` |
| URI (Neo4j) | `neo4j://127.0.0.1:7687` |

**DBeaver：** 新建连接 → Neo4j → Connection URL 填 `bolt://127.0.0.1:7687`，Database 填 `neo4j`，用户 `neo4j`，密码 `dev-password`。

**浏览器：** http://127.0.0.1:7474 → Connect URL `bolt://localhost:7687` → 同上账号。

当前数据来自 `deploy/db/neo4j-init.cypher`：7 个节点（Account 3、Case 1、Event 2、Subject 1），案件 id 是 `case-demo-2`。

**命令行：**

```bash
docker exec -it b221-neo4j cypher-shell -u neo4j -p dev-password -d neo4j
```

**示例查询：**

```cypher
MATCH (n)
RETURN labels(n)[0] AS label, count(*) AS n
ORDER BY label;
```

---

## Redis — `b221-redis`

| 字段 | 值 |
|------|-----|
| Host | `127.0.0.1` |
| Port | `6379` |
| Password | 无（`requirepass` 为空） |
| Database index | `0` |

**DBeaver：** 新建连接 → Redis → Host / Port 如上；Authentication 留空。

当前 DB 0 的 key 数是 0。compose 只开了 AOF（`redis-server --appendonly yes`），没有写入演示 key。

**命令行：**

```bash
docker exec -it b221-redis redis-cli
```

---

## Redpanda (Kafka API) — `b221-redpanda`

| 字段 | 值 |
|------|-----|
| Bootstrap servers | `127.0.0.1:9092` |
| Admin API | http://127.0.0.1:9644 |
| Security | PLAINTEXT（无 SASL / TLS） |
| Username / Password | 无 |

**DBeaver：** 新建连接 → Apache Kafka → Bootstrap servers 填 `127.0.0.1:9092`。

容器当前是 Exited (1)，Test Connection 会失败。拉起来后再连：

```bash
cd deploy && docker-compose up -d redpanda
docker exec -it b221-redpanda rpk cluster health
```

这份 compose 对外只有 `9092` 和 `9644`，没有 Schema Registry 端口。

---

## Qdrant — `qdrant`（非 221b-explore compose）

| 字段 | 值 |
|------|-----|
| HTTP API | http://127.0.0.1:6333 |
| gRPC | `127.0.0.1:6334` |
| Dashboard | http://127.0.0.1:6333/dashboard |
| API Key | 无 |

**DBeaver：** 无内置 Qdrant 数据源。用浏览器打开 Dashboard，或用 HTTP 客户端打 REST API。

```bash
curl -s http://127.0.0.1:6333/healthz
```

---

## 同一端口上的另一份 compose

根目录 `docker-compose.yaml` 使用另一组容器名和库结构。它和 `deploy/` 都绑定 `5432`、`7474`、`7687`、`6379`、`9092`，两套不能同时占这些端口。现在听这些端口的是上表的 `b221-*` 容器。

| 项 | 正在使用的 `deploy/docker-compose.yaml` | 根目录 `docker-compose.yaml` |
|----|------------------------------------------|------------------------------|
| Postgres 容器 | `b221-postgres` | `221b-postgres` |
| Postgres 库名 | `221b` | `b221` |
| Postgres 镜像 | `postgres:14` | `postgres:16-alpine` |
| Postgres 用户 / 口令 | `b221` / `dev-password` | `b221` / `dev-password` |
| 初始化脚本 | `deploy/db/schema.sql`、`deploy/db/seed.sql` | `infra/db/postgres-schema.sql`、`infra/db/postgres-seed.sql` |
| 业务表 | 上面 14 张 v2.1 表，案件字段是 `state` | 同一份 v2.1 脚本，库名是 `b221` |
| Neo4j 容器 | `b221-neo4j`（5.15） | `221b-neo4j`（5.13） |
| Redis 容器 | `b221-redis` | `221b-redis` |
| Redpanda | `b221-redpanda`，端口 9092、9644 | `221b-redpanda`，另有 8081 |

连上 `127.0.0.1:5432` 时，库名填 `221b`。JDBC 指向库 `b221` 会连到错误的库名。

---

## 启动

**Business 栈（`:5432` 等）：**

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/deploy
docker-compose up -d postgres neo4j redis redpanda
```

Postgres 的表和种子只在数据卷第一次初始化时从 `deploy/db/*.sql` 装入。卷已经有数据时，再次 `up` 不会重跑这些脚本。

**Agent Database（`:5433`）：**

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-ai-agent/deploy
docker compose -f docker-compose-agent.yaml up -d
```

Agent 库表结构只在 `agent_pg_data` 卷第一次初始化时从 `db/agent-schema.sql` 和 `db/agent-seed.sql` 装入。

**维护：** Business 连接字段以 `deploy/docker-compose.yaml` 为准；Agent 以 `221b-ai-agent/deploy/docker-compose-agent.yaml` 为准。  
**核对：** 2026-11-21，对应当时正在运行的 `b221-postgres`、`b221-neo4j`、`b221-redis`；Agent 栈见上文启动命令。
