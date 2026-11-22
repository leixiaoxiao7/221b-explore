# 面试口径

这是面试 demo，不是 221b 的官方接口，也不是已上线系统。

可以说四个仓库在本地一起跑：Go 用 PostgreSQL（RLS 租户隔离）完成调查主路径，GetGraph 优先读 Neo4j、PG 兜底，白板调 Go HTTP，Python 服务目前是可测的骨架。

不要把下面几件说成已经做好：

- 生产环境用过 LangGraph、NebulaGraph 或北向 MCP
- 当前 `221b-ai-agent` 会调查案件或写数据库
- `TraceFunds` 证明了同一笔钱的归因。它是时间单调、有跳数上限的交易链

现场可复现的 Agent 路径是 `221b-go/cmd/agent-sim`。真 LLM 还没接到请求路径上。

演示步骤看 `docs/interview-demo.md`。与代码不一致时，以代码为准，并改文档，不改代码去迎合文档。
