# 跨仓库契约

按今天已经接上的线来改。缺的连接不要补成“顺手实现”。

## 已经接上

- 白板只访问 Go HTTP。`VITE_API_BASE` 默认 `http://127.0.0.1:8000`。调用集中在 `221b-web/src/api.js` 和 `src/sse.js`。
- 开发登录：Go 进程要有 `B221_DEV_LOGIN=1`，否则登录页贴 `221b-go/cmd/devtoken` 签发的 JWT。
- 身份只来自 token。固定人物在 `221b-web/src/personas.js`，与注入用户一致：`analyst_david`、`mlro_frank`、`hk_client_alice`、`supervisor_linda` 属于 `bank-hk-01`，`analyst_grace` 属于 `bank-th-01`；`ingest` 是 API 接入身份（ingestor），不浏览案件。
- Go 案件、图、事件在 PostgreSQL `221b`（b221-postgres:5432，RLS 走 `b221_app`）。GetGraph 优先读 Neo4j（b221-neo4j:7687），回落 PG `graph_nodes`/`graph_edges`。金额是 `amount_minor int64` 加 `currency`。
- `thread_id` 等于 `case_id`。每次 `StartInvestigation` 新生成 `run_id`。
- Agent 门在 `:8100`，委托 token 由 Go 签发（`act=agent-sim`，`aud=b221-agent`，带 `case_id` 和 `run_id`，不超过 10 分钟）。本仓库里的可复现代理是 `221b-go/cmd/agent-sim`。

## 还没有接上

- `221b-ai-agent/agent.py` 不调用 `:8000`、`:8100`，也不读数据库。现有路由只有 `GET /health` 和 `POST /query`。
- 运行栈是 `deploy/docker-compose.yaml`：PG 和 Redis 已接 `221b-go`；Neo4j 只服务 GetGraph（`B221_NEO4J_ENABLED=0` 关闭并回落 PG）。根 `docker-compose.yaml` 与 `infra/db/*.sql` 是目标平台，不会被运行栈执行。
- 根 README 写的五个 MCP 工具写库、LangGraph Checkpointer，属于后续里程碑，不是 Agent 的当前行为。

白板不访问 `:8100` 和 `:7000`。Agent 不绕过 Go 直接写库。
