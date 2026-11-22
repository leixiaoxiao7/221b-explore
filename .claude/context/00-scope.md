# 开发范围

> 打开 `221b-explore` 这个目录做平行开发和测试时的范围

本目录是四个 Git 仓库放在一起的本地工作区，不是一个 Go module。

可以同时改的范围：

- `221b-go/`：Kratos 后端
- `221b-web/`：Vue 3 调查白板
- `221b-ai-agent/`：Python Agent
- 本仓库根：Makefile、docker-compose、docs、infra、scripts、deploy、`.cursor`、`.claude`

冲突时按这个顺序信：

1. 当前代码。
2. `221b-go/` 内的改动：`221b-go/.cursor/rules`、`221b-go/.claude/context`、`221b-go/opus-5.5-complete.md` §5。
3. `221b-web/README.md` 的「不做」，`221b-ai-agent/README.md` 的 “What runs today”。
4. 根 `README.md` 只作目标叙述。里面的 LangGraph、MCP 写库、Checkpointer 落 PostgreSQL 还没有接上。

`221b-go` 规则禁止 Python、前端、LangGraph。那条只禁止把它们写进 Go 模块。本目录本来就要改 `221b-web` 和 `221b-ai-agent`。

一次只做用户点名的仓库和行为。没有点名时停下来问，不自行开始：

- M6：让 `221b-go` 连接 PostgreSQL、Neo4j、Redis
- M7：让 `221b-ai-agent` 接上 LangGraph 或 MCP

`.cursor/rules` 与本目录是同一套规则。改一边时改另一边。
