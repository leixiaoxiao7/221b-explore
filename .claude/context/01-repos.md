# 仓库地图

> 路径相对于本目录。不存在 `techs/`、`examples/`、`../221b`

| 路径 | 仓库 | 现在实际有的 |
|---|---|---|
| `221b-go/` | `221b-go` | Kratos 服务，数据在 PostgreSQL `221b`（b221-postgres:5432，RLS）。HTTP `:8000`，gRPC `:9000`，Agent 门 `:8100`。GetGraph 优先 Neo4j（b221-neo4j），回落 PG |
| `221b-web/` | `221b-web` | Vite + Vue 3。开发端口 `:5173`，只调 Go HTTP |
| `221b-ai-agent/` | `221b-ai-agent` | FastAPI。`GET /health`、`POST /query` 回显。`:7000` |
| `Makefile`、`docker-compose.yaml`、`docs/`、`infra/`、`scripts/`、`deploy/` | `221b-explore` | 聚合脚本和运行环境。`deploy/docker-compose.yaml` 是运行栈，数据库被 Go 使用 |

Go 规范文档在 `221b-go/` 里面，不在本目录根：

- `221b-go/opus-5.5-complete.md`：冻结契约、M0–M5、测试清单
- `221b-go/AGENTS.md`：Kratos 分层
- `221b-go/.cursor/rules`：用 Go 子目录当工作区根来写的。这里要加上 `221b-go/` 前缀

`221b-go` 规则里的 `opus-5.5.md`、`开发计划.md` 仍然不要当规范。根 `README.md` 的架构图同样不要当成已实现清单。

本地入口：

```bash
make start-business  # 起 PG :5432、Neo4j、Redis（demo 栈）
make seed-data       # 注入富数据（含 Neo4j 同步）
make test-agent      # 221b-ai-agent
cd 221b-go && go test -race -count=1 ./...   # Go 门禁
cd 221b-web && npm run build                 # 白板构建
```

四个文件夹一起看时，用 `221b-explore.code-workspace`。
