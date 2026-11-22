# 221b-ai-agent 能力清单

## 一句话

Python Agent 在 Go 业务库之外运行：平时用 **Agent DB（`:5433`）** 管会话与知识；需要查案、追链、写结论时经 **MCP + 委托 token** 回调 Go，**不直连** Business DB。除四项平台能力外，还可做 **分析智囊（对话式 AI Chatbot）**。

---

## 五项能力

| # | 能力 | 做什么 | 主要落点（规划 / 已有） |
|---|------|--------|-------------------------|
| 1 | **受托协查** | 接 `StartInvestigation`，编排 LangGraph，调用 MCP：`get_case_brief`、`expand_neighborhood`、`trace_funds`、`radix_search`、`propose_finding`；向 Go 推送 `text_delta` / run 生命周期 | 行为规范：`221b-go/cmd/agent-sim`；目标实现：M7 `221b-ai-agent` |
| 2 | **会话管理** | 一案一线程（`thread_id = case_id`），Checkpointer 落盘，支持跨天续查 | Agent DB `checkpoints`（已建表） |
| 3 | **知识库** | 按案件类型选 SOP；沉淀「问题类型 → 工具/参数」经验；后续可接 RAG | `sop_templates`、`action_knowledge`（已建表） |
| 4 | **记忆与画像** | 短期事实/假设/待办；分析师语言与协作偏好 | `investigation_memory`、`user_profiles`（已建表） |
| 5 | **分析智囊（AI Chatbot）** | 分析师自然语言提问，自动回复与案情解读（读会话记忆 + 可选 MCP 只读工具）；对话写入 `conversations`；**正式结论仍走** `propose_finding` 与四眼复核 | 目标：`POST /query` 扩成聊天 API；白板侧 Copilot / `chatText` 展示流式回复 |

---

## 与周边组件的分工

```text
白板 (:5173) ──HTTP──► Go (:8000)     立案、图、复核、SSE 事件
Go adler ──REST──► Agent (:7000)      开工调查（委托 token + MCP URL）
Agent ──MCP──► Go Agent 门 (:8100)    工具调用与审计（案件级 token）
Agent ──直连──► Agent DB (:5433)      会话 / 对话 / SOP / 记忆（不写 Business DB）
```

智囊模式：**不替代**「开始调查」主路径；适合解释证据、建议下一步、回答培训式问题。

---

## 当前实现状态（面试口径）

| 能力 | 代码现状 |
|------|----------|
| 受托协查 | ✅ 可演示：`221b-go/cmd/agent-sim`；❌ Python 未接 LangGraph/MCP |
| 会话 / 知识 / 记忆表 | ✅ `221b-ai-agent/deploy/db/agent-schema.sql` + compose `:5433`；❌ Python 未读写 |
| 分析智囊 | ⚠️ `POST /query` 仅回显 `Received: …`；依赖 M7 接 LLM 与 `conversations` |

---

## 入口与文档

| 项 | 位置 |
|----|------|
| 服务骨架 | `221b-ai-agent/agent.py`（`:7000`） |
| Agent DB | `221b-ai-agent/deploy/docker-compose-agent.yaml` |
| MCP 契约 | `221b-go/internal/mcphandler/tools.go`、`221b-go/opus-5.5-complete.md` § M4 |
| Agent 库设计 | `docs/Agent数据库方案.md` |
| 开发任务 | `WHAT_TO_DO_NEXT.md` 任务 2 |
| 现场演示 | `docs/interview-demo.md` |