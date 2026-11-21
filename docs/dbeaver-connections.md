# 数据库连接信息（DBeaver / 客户端）

本机 Docker 容器对外映射到 `127.0.0.1`（或 `localhost`）。以下为**开发环境默认口令**，勿用于生产。

221b 四件套由 `deploy/docker-compose.yaml` 启动；**Qdrant** 为本机其它 compose 起的容器，与 221b 仓库无绑定关系。

---

## 一览

| 服务 | 容器名 | 主机端口 | DBeaver 驱动 / 连接类型 | 状态参考 |
|------|--------|----------|-------------------------|----------|
| PostgreSQL | `b221-postgres` | 5432 | PostgreSQL | 运行中 |
| Neo4j | `b221-neo4j` | 7474 (HTTP), 7687 (Bolt) | Neo4j | 运行中 |
| Redis | `b221-redis` | 6379 | Redis | 运行中 |
| Redpanda (Kafka) | `b221-redpanda` | 9092, 9644 | Apache Kafka | 常为停止（镜像/网络） |
| Qdrant | `qdrant` | 6333, 6334 | 无官方 DBeaver 驱动；用 HTTP / Dashboard | 运行中（若本机已起） |

---

## PostgreSQL — `b221-postgres`

| 字段 | 值 |
|------|-----|
| Host | `127.0.0.1` |
| Port | `5432` |
| Database | `221b` |
| Username | `b221` |
| Password | `dev-password` |
| JDBC URL | `jdbc:postgresql://127.0.0.1:5432/221b` |

**DBeaver：** 新建连接 → PostgreSQL → 填上表字段 → Test Connection。

**命令行（无本机 `psql` 时）：**

```bash
docker exec -it b221-postgres psql -U b221 -d 221b
```

**示例查询：**

```sql
SELECT case_id, tenant_id, state FROM cases;
```

---

## Neo4j — `b221-neo4j`

| 字段 | 值 |
|------|-----|
| Host | `127.0.0.1` |
| Bolt Port | `7687` |
| HTTP Port | `7474`（Browser） |
| Username | `neo4j` |
| Password | `dev-password` |
| URI (Bolt) | `bolt://127.0.0.1:7687` |
| URI (Neo4j) | `neo4j://127.0.0.1:7687` |

**DBeaver：** 新建连接 → Neo4j → Connection URL 填 `bolt://127.0.0.1:7687`，用户 `neo4j`，密码 `dev-password`。

**浏览器：** http://127.0.0.1:7474 → Connect → 同上账号。

**命令行：**

```bash
docker exec -it b221-neo4j cypher-shell -u neo4j -p dev-password
```

图数据初始化脚本：`deploy/db/neo4j-init.cypher`（需手动执行过或跑过 `deploy/start-db.sh` 中的导入步骤）。

---

## Redis — `b221-redis`

| 字段 | 值 |
|------|-----|
| Host | `127.0.0.1` |
| Port | `6379` |
| Password | （无，默认未设） |
| Database index | `0`（默认） |

**DBeaver：** 新建连接 → Redis → Host / Port 如上；Authentication 留空。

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
| Security | PLAINTEXT（无 SASL/TLS） |
| Username / Password | 无 |

**DBeaver：** 新建连接 → Apache Kafka → Bootstrap servers 填 `127.0.0.1:9092`。

**说明：** 容器若未运行，DBeaver 无法连接。先在本机执行 `cd deploy && docker-compose up -d redpanda`，并确认 `docker ps` 中 `b221-redpanda` 为 Up。此前因镜像源问题，`latest` 镜像曾异常退出，需换可用镜像后再启。

**命令行检查：**

```bash
docker exec -it b221-redpanda rpk cluster health
```

---

## Qdrant — `qdrant`（非 221b-explore compose）

| 字段 | 值 |
|------|-----|
| HTTP API | http://127.0.0.1:6333 |
| gRPC | `127.0.0.1:6334` |
| Dashboard | http://127.0.0.1:6333/dashboard |
| API Key | 默认无（当前容器未配置） |

**DBeaver：** 无内置 Qdrant 数据源。可用浏览器打开 Dashboard，或用 HTTP 客户端访问 REST API。

**健康检查：**

```bash
curl -s http://127.0.0.1:6333/healthz
```

---

## 与 monorepo 根目录 `docker-compose.yaml` 的差异

仓库根目录还有一份全栈 compose（数据库名 `b221`、Postgres 16 等）。**你当前截图与 `deploy/` 脚本一致时，请以本节 `deploy` 配置为准**（库名 `221b`、Postgres 14）。

| 项 | `deploy/docker-compose.yaml` | 根目录 `docker-compose.yaml` |
|----|------------------------------|------------------------------|
| Postgres DB 名 | `221b` | `b221` |
| Postgres 镜像 | `postgres:14` | `postgres:16-alpine` |
| Redpanda 镜像 | `docker.redpanda.com/.../redpanda:latest` | `redpandadata/redpanda:v23.2.18` |

---

## 启动与验证

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/deploy
docker-compose up -d postgres neo4j redis redpanda
./verify-db.sh
```

Docker Hub 不可达时，需配置 registry mirror（见仓库运维记录）；否则 `docker-compose pull` 会失败。

---

**维护：** 与 `deploy/docker-compose.yaml` 环境变量同步更新。  
**生成：** 2026-11-21