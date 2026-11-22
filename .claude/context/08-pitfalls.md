# 坑点

1. 只打开本目录时，Source Control 跟踪的是 `221b-explore`。在 `221b-go` 里改完点 Sync，推不进 `221b-go`。进对应子目录提交，或打开 `221b-explore.code-workspace` 后选中那个仓库。
2. 根 `README.md` 把 MCP 写库和 LangGraph 写成了当前数据流。以 `221b-ai-agent/agent.py` 和 `deploy/docker-compose.yaml` 开头的注释为准：Go 走 PostgreSQL，图读 Neo4j，Agent 只回显。
3. Go 进程连 PostgreSQL（b221-postgres:5432）和 Redis；Neo4j 只服务 GetGraph，可回落 PG。起服务前先起 `deploy` 的 compose。
4. `make test-web` 是生产构建。没有测试脚本不算失败。
5. `221b-web/README.md` 的 A8/A9 仍写“待后续里程碑”。Go 的 M3/M5 代码已经在。改白板前先看 `src/`。
6. `221b-go/.cursor/rules` 写“工作区根即本仓库，不存在上级”。那是子目录单独打开时的说法。本目录里 Go 文件在 `221b-go/` 下。`techs/` 和 `examples/` 仍然不存在。
7. 不手改 `221b-go` 的 `*.pb.go`、`*_grpc.pb.go`、`*_http.pb.go`。
8. compose 里的数据库口令只给本地 demo。不复制进业务代码，不新增密钥文件。
9. 运行栈 schema 在 `deploy/db/schema.sql`；`infra/db/postgres-schema.sql`、`neo4j-init.cypher` 是目标 schema，不是运行栈。
