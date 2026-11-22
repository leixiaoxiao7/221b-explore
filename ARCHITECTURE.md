# 221b-explore 架构图解

> **可视化系统架构 - 适合面试展示**

---

## 📐 系统全景图 (宏观)

```
┌───────────────────────────────────────────────────────────────────────────┐
│                                                                           │
│                          🌐 浏览器层 (Port 5173)                          │
│                                                                           │
│    ┌─────────────────────────────────────────────────────────────┐      │
│    │                    221b-web (Vue 3)                          │      │
│    │                                                              │      │
│    │  ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌──────────┐       │      │
│    │  │案件列表   │ │证据管理   │ │图谱可视化│ │AI Copilot│       │      │
│    │  └──────────┘ └──────────┘ └──────────┘ └──────────┘       │      │
│    │                                                              │      │
│    │  技术: Vue 3 + Vite + D3.js + EventSource (SSE)             │      │
│    └─────────────────────────────────────────────────────────────┘      │
│                                                                           │
└───────────────────────────────┬───────────────────────────────────────────┘
                                │
                        HTTP/SSE (JSON)
                                │
┌───────────────────────────────▼───────────────────────────────────────────┐
│                                                                           │
│                          ⚙️ 应用层 (Port 8000)                           │
│                                                                           │
│    ┌─────────────────────────────────────────────────────────────┐      │
│    │                  221b-go (Go Backend)                        │      │
│    │                                                              │      │
│    │  ┌───────────────────────────────────────────────────────┐  │      │
│    │  │  HTTP/gRPC Server (Kratos Framework)                  │  │      │
│    │  │    • JWT Authentication                                │  │      │
│    │  │    • RLS (Row Level Security)                          │  │      │
│    │  │    • Rate Limiting                                     │  │      │
│    │  │    • Audit Logging (Hash Chain)                        │  │      │
│    │  └───────────────────────────────────────────────────────┘  │      │
│    │                                                              │      │
│    │  ┌───────────────────────────────────────────────────────┐  │      │
│    │  │  Service Layer (DTO ↔ DO)                             │  │      │
│    │  │    • AdlerService    • GraphService                    │  │      │
│    │  │    • CopilotService  • EvidenceService                 │  │      │
│    │  └───────────────────────────────────────────────────────┘  │      │
│    │                                                              │      │
│    │  ┌───────────────────────────────────────────────────────┐  │      │
│    │  │  Biz Layer (Domain Logic)                             │  │      │
│    │  │    • AdlerUseCase (案件逻辑)                           │  │      │
│    │  │    • GraphUseCase (图谱逻辑)                           │  │      │
│    │  │    • AgentGateway (Agent委托)                          │  │      │
│    │  │    • BankAdapter (外部API)                             │  │      │
│    │  └───────────────────────────────────────────────────────┘  │      │
│    │                                                              │      │
│    │  ┌───────────────────────────────────────────────────────┐  │      │
│    │  │  Data Layer (Repository)                              │  │      │
│    │  │    • AdlerCaseRepo (PG)  • GraphRepo (Neo4j)          │  │      │
│    │  │    • AlertSeenRepo (Redis) • EventStore (Audit)       │  │      │
│    │  └───────────────────────────────────────────────────────┘  │      │
│    │                                                              │      │
│    │  技术: Go 1.22 + Kratos + Wire DI + gRPC                    │      │
│    └─────────────────────────────────────────────────────────────┘      │
│                                                                           │
└─────┬─────────────┬─────────────┬─────────────┬─────────────────────────┘
      │             │             │             │
      │ MCP         │ SQL         │ Cypher      │ Redis
      │ (HTTP)      │             │             │ Protocol
      │             │             │             │
┌─────▼────┐  ┌─────▼─────┐  ┌───▼─────┐  ┌───▼──────┐
│          │  │           │  │         │  │          │
│ AI Layer │  │  Storage  │  │  Graph  │  │  Cache   │
│          │  │   Layer   │  │  Layer  │  │  Layer   │
│  (7000)  │  │  (5432)   │  │ (7687)  │  │  (6379)  │
└──────────┘  └───────────┘  └─────────┘  └──────────┘
```

---

## 🔀 数据流详图 (微观)

### 流程 1: 告警接入 → 立案

```
外部银行系统
      │
      │ Alert JSON
      ▼
┌─────────────────────────────────────────┐
│  HTTP POST /api/v1/alerts               │
│  Authorization: Bearer <ingest_token>   │
└─────────────────────────────────────────┘
      │
      ▼
┌─────────────────────────────────────────┐
│  221b-go: AdlerService.IngestAlert()    │
│                                         │
│  1. 验证JWT + RLS                        │
│  2. 检查幂等性 (Redis)                   │
│  3. 解析Alert结构                        │
└─────────────────────────────────────────┘
      │
      ▼
┌─────────────────────────────────────────┐
│  AdlerUseCase.OpenOrAppend()            │
│                                         │
│  if (alert_id已存在):                    │
│    并案 (AppendToCase)                   │
│  else:                                   │
│    立案 (OpenNewCase)                    │
└─────────────────────────────────────────┘
      │
      ▼
┌─────────────────────────────────────────────────────────┐
│  数据写入 (同一事务)                                      │
│                                                         │
│  PostgreSQL:                                            │
│    • INSERT INTO alerts (raw, tenant_id, case_id)      │
│    • INSERT INTO cases (state=pending, priority, ...)  │
│    • INSERT INTO orders (从Alert提取交易)               │
│    • INSERT INTO graph_nodes (从Alert提取主体)          │
│    • INSERT INTO graph_edges (owns关系)                 │
│    • INSERT INTO audit_events (action=alert_received)  │
│                                                         │
│  Neo4j:                                                 │
│    • MERGE (n:Node {node_id: ...})                     │
│    • MERGE (a:Node)-[:OWNS]->(b:Node)                  │
│                                                         │
│  Redis:                                                 │
│    • SET alert:processed:{alert_id} = 1 EX 604800      │
└─────────────────────────────────────────────────────────┘
      │
      ▼
┌─────────────────────────────────────────┐
│  HTTP 200 OK                            │
│  { "case_id": "...", "action": "..." }  │
└─────────────────────────────────────────┘
```

---

### 流程 2: 启动调查 → Agent分析

```
前端 (分析师点击"启动调查")
      │
      ▼
┌─────────────────────────────────────────────────┐
│  HTTP POST /api/v1/cases/{case_id}/start        │
│  Authorization: Bearer <analyst_jwt>            │
└─────────────────────────────────────────────────┘
      │
      ▼
┌─────────────────────────────────────────────────┐
│  221b-go: CaseService.StartInvestigation()      │
│                                                 │
│  1. 验证JWT (提取user_id, role, tenant_id)      │
│  2. 检查权限 (analyst角色)                       │
│  3. 验证状态 (pending → running)                 │
└─────────────────────────────────────────────────┘
      │
      ▼
┌─────────────────────────────────────────────────┐
│  AdlerUseCase.StartInvestigation()              │
│                                                 │
│  • UPDATE cases SET state='running'             │
│  • INSERT audit_events                          │
└─────────────────────────────────────────────────┘
      │
      ▼
┌─────────────────────────────────────────────────────────────┐
│  AgentGateway.StartInvestigation()                          │
│                                                             │
│  1. 生成委托Token (delegation_jwt)                          │
│     Claims: {                                               │
│       "sub": "agent",                                       │
│       "delegated_by": user_id,                              │
│       "tenant_id": tenant_id,                               │
│       "allowed_tools": ["get_case", "update_draft"],        │
│       "exp": now + 5min                                     │
│     }                                                        │
│                                                             │
│  2. HTTP POST → 221b-ai-agent:7000/investigate              │
│     Authorization: Bearer <delegation_jwt>                  │
│     Body: { "case_id": "..." }                              │
└─────────────────────────────────────────────────────────────┘
      │
      ▼
┌───────────────────────────────────────────────────────────────┐
│  221b-ai-agent: InvestigationGraph                            │
│                                                               │
│  Node 1: 预处理                                               │
│    • 验证delegation_jwt                                       │
│    • 提取case_id, tenant_id                                   │
│                                                               │
│  Node 2: MCP GetCase                                          │
│    • HTTP GET → 221b-go:8000/mcp/get_case                    │
│    • Header: Authorization: Bearer <delegation_jwt>          │
│    • 返回: 案件详情 (subjects, orders, evidences)             │
│                                                               │
│  Node 3: 分析节点 (LLM推理)                                   │
│    • Prompt: "分析案件, 识别缺失信息"                          │
│    • LLM返回: { "missing": ["kyc_for_张伟"] }                │
│                                                               │
│  Node 4: 条件分支                                             │
│    • if (missing): 补充证据                                    │
│    • else: 生成报告                                           │
│                                                               │
│  Node 5: MCP CallBankAdapter                                  │
│    • HTTP POST → 221b-go:8000/mcp/call_bank_adapter          │
│    • Body: { "action": "get_kyc", "subject": "张伟" }        │
│    • 221b-go调用外部API → 返回KYC数据                         │
│    • 221b-go写入evidences表 (evidence_id: "ev-001")          │
│                                                               │
│  Node 6: 实体归并分析 (LLM推理)                               │
│    • Prompt: "分析图中是否有重复主体"                          │
│    • LLM识别: "张伟" 和 "CHEUNG WAI" 相似度0.95               │
│                                                               │
│  Node 7: 写入归并建议                                          │
│    • INSERT INTO entity_merge_suggestions                     │
│      (node_ids, merged_name, reason, confidence)             │
│                                                               │
│  Node 8: 生成报告草稿 (LLM推理)                               │
│    • Prompt: "生成风险建议和报告草稿, 引用证据ID"              │
│    • LLM输出:                                                 │
│        risk_suggestion: "主体张伟为PEP [EV-001]..."           │
│        report_draft: "调查发现主体张伟 [EV-001] 涉及..."      │
│                                                               │
│  Node 9: MCP UpdateCaseDraft                                  │
│    • HTTP POST → 221b-go:8000/mcp/update_case_draft          │
│    • Body: { "case_id", "risk_suggestion", "report_draft" }  │
│    • 221b-go执行:                                             │
│        - UPDATE cases SET risk_suggestion=..., report_draft=..., │
│                           state='waiting_human'               │
│        - INSERT audit_events (operator_kind='agent')         │
│                                                               │
│  Node 10: 持久化会话                                           │
│    • INSERT INTO checkpoints (thread_id, checkpoint)          │
│    • INSERT INTO conversations (role, content)                │
└───────────────────────────────────────────────────────────────┘
      │
      ▼
┌─────────────────────────────────────────┐
│  HTTP 200 OK                            │
│  { "status": "completed" }              │
└─────────────────────────────────────────┘
      │
      ▼
前端轮询 GET /api/v1/cases/{case_id}
看到 state='waiting_human'
显示AI生成的草稿
```

---

### 流程 3: 人工确认归并 → MLRO审批

```
前端 (分析师点击"确认归并")
      │
      ▼
┌─────────────────────────────────────────────────────────┐
│  HTTP POST /api/v1/graph/merge                          │
│  Authorization: Bearer <analyst_jwt>                    │
│  Body: { "suggestion_id": "...", "action": "approve" }  │
└─────────────────────────────────────────────────────────┘
      │
      ▼
┌───────────────────────────────────────────────────┐
│  221b-go: GraphService.ConfirmMerge()             │
│                                                   │
│  1. 验证权限 (analyst可确认归并)                   │
│  2. 查询entity_merge_suggestions                  │
│  3. 执行归并操作                                   │
└───────────────────────────────────────────────────┘
      │
      ▼
┌─────────────────────────────────────────────────────────┐
│  GraphUseCase.MergeEntities()                           │
│                                                         │
│  事务开始:                                               │
│    • UPDATE graph_nodes                                 │
│        SET display_name = '张伟',                       │
│            props = jsonb_set(props, '{merged_from}',    │
│                              '["node-002"]')            │
│        WHERE node_id IN ('node-001', 'node-002')        │
│                                                         │
│    • UPDATE graph_edges                                 │
│        SET from_node_id = 'node-001'                    │
│        WHERE from_node_id = 'node-002'                  │
│                                                         │
│    • UPDATE entity_merge_suggestions                    │
│        SET review_status = 'approved',                  │
│            merge_executed = true,                       │
│            reviewed_by = 'alice'                        │
│                                                         │
│    • INSERT INTO audit_events                           │
│        (action='entity_merge_confirmed',                │
│         operator_kind='human')                          │
│                                                         │
│    • DELETE FROM Redis                                  │
│        DEL case:{case_id}:graph:nodes                   │
│        DEL case:{case_id}:graph:edges                   │
│                                                         │
│  事务提交                                                │
└─────────────────────────────────────────────────────────┘
      │
      ▼
┌─────────────────────────────────────────┐
│  HTTP 200 OK                            │
└─────────────────────────────────────────┘

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

前端 (MLRO点击"批准结案")
      │
      ▼
┌─────────────────────────────────────────────────────────┐
│  HTTP POST /api/v1/cases/{case_id}/review               │
│  Authorization: Bearer <mlro_jwt>                       │
│  Body: { "decision": "approve", "comment": "证据充分" }  │
└─────────────────────────────────────────────────────────┘
      │
      ▼
┌───────────────────────────────────────────────────┐
│  221b-go: CaseService.SubmitReview()              │
│                                                   │
│  1. 验证JWT (提取user_id, role)                   │
│  2. 检查权限 (只有MLRO可审批)                      │
│  3. 验证状态 (waiting_human → done)               │
└───────────────────────────────────────────────────┘
      │
      ▼
┌─────────────────────────────────────────────────────────┐
│  AdlerUseCase.SubmitReview()                            │
│                                                         │
│  事务开始:                                               │
│    • INSERT INTO case_reviews                           │
│        (case_id, reviewer_user_id, decision, comment)   │
│                                                         │
│    • UPDATE cases                                       │
│        SET state = 'done',                              │
│            closed_at = NOW()                            │
│        WHERE case_id = $1                               │
│                                                         │
│    • INSERT INTO audit_events                           │
│        (action='review_submitted',                      │
│         operator_kind='human',                          │
│         operator_user_id=<mlro_id>)                     │
│                                                         │
│  事务提交                                                │
└─────────────────────────────────────────────────────────┘
      │
      ▼
┌─────────────────────────────────────────┐
│  HTTP 200 OK                            │
│  { "state": "done" }                    │
└─────────────────────────────────────────┘
      │
      ▼
案件结案 ✅
```

---

## 🔐 委托鉴权时序图

```
┌──────┐         ┌─────────┐         ┌────────────┐         ┌─────────┐
│ Web  │         │221b-go  │         │221b-ai-agent│         │221b-go  │
│      │         │(Backend)│         │  (Agent)    │         │ (MCP)   │
└───┬──┘         └────┬────┘         └─────┬──────┘         └────┬────┘
    │                 │                    │                      │
    │  1. POST /copilot/chat               │                      │
    │  Bearer <user_jwt>                   │                      │
    ├────────────────►│                    │                      │
    │                 │                    │                      │
    │                 │ 2. 解析user_jwt     │                      │
    │                 │    提取: user_id=123│                      │
    │                 │          role=analyst│                     │
    │                 │          tenant_id=t1│                     │
    │                 │                    │                      │
    │                 │ 3. 生成delegation_jwt│                     │
    │                 │    Claims: {        │                      │
    │                 │      sub: "agent"   │                      │
    │                 │      delegated_by: 123│                    │
    │                 │      tenant_id: "t1"│                      │
    │                 │      allowed_tools: [...]│                 │
    │                 │      exp: +5min     │                      │
    │                 │    }                │                      │
    │                 │                    │                      │
    │                 │ 4. POST /chat       │                      │
    │                 │    Bearer <delegation_jwt>                 │
    │                 ├───────────────────►│                      │
    │                 │                    │                      │
    │                 │                    │ 5. 验证delegation_jwt │
    │                 │                    │    提取: tenant_id    │
    │                 │                    │                      │
    │                 │                    │ 6. LLM推理: 需要调用  │
    │                 │                    │    MCP GetCase       │
    │                 │                    │                      │
    │                 │                    │ 7. POST /mcp/get_case│
    │                 │                    │    Bearer <delegation_jwt>│
    │                 │                    ├─────────────────────►│
    │                 │                    │                      │
    │                 │                    │                      │ 8. 验证delegation_jwt
    │                 │                    │                      │    检查: allowed_tools包含get_case
    │                 │                    │                      │          tenant_id = "t1"
    │                 │                    │                      │
    │                 │                    │                      │ 9. 执行SQL (RLS自动注入)
    │                 │                    │                      │    SELECT * FROM cases
    │                 │                    │                      │    WHERE case_id = $1
    │                 │                    │                      │      AND tenant_id = 't1'
    │                 │                    │                      │
    │                 │                    │ 10. 返回案件数据       │
    │                 │                    │◄─────────────────────┤
    │                 │                    │                      │
    │                 │                    │ 11. 继续推理...       │
    │                 │                    │     生成最终回复      │
    │                 │                    │                      │
    │                 │ 12. 返回AI回复       │                      │
    │                 │◄───────────────────┤                      │
    │                 │                    │                      │
    │ 13. SSE流式输出  │                    │                      │
    │◄────────────────┤                    │                      │
    │ data: {"type":"text","content":"..."}│                      │
    │◄────────────────┤                    │                      │
    │ data: {"type":"done"}                │                      │
    │◄────────────────┤                    │                      │
    │                 │                    │                      │
```

**关键安全点**:
1. ✅ Web只持有user_jwt, 无法直接访问Agent
2. ✅ Agent持有delegation_jwt, 但权限受限 (5min过期, 工具白名单)
3. ✅ MCP接口验证delegation_jwt + 检查allowed_tools
4. ✅ SQL自动注入tenant_id过滤 (RLS)
5. ✅ 所有操作记录到audit_events (operator_kind='agent')

---

## 🗄️ 数据库ER图

### Business DB (PostgreSQL :5432)

```
┌─────────────────┐
│     tenants     │
│─────────────────│
│ tenant_id (PK)  │───┐
│ name            │   │
│ tier            │   │
│ status          │   │
└─────────────────┘   │
                      │
        ┌─────────────┴──────────────────────────────┐
        │                                            │
        │ tenant_id (FK)                             │ tenant_id (FK)
┌───────▼─────────┐                          ┌───────▼─────────┐
│      users      │                          │      cases      │
│─────────────────│                          │─────────────────│
│ id (PK)         │───┐                      │ case_id (PK)    │───┐
│ username        │   │                      │ tenant_id (FK)  │   │
│ tenant_id (FK)  │   │                      │ state           │   │
│ role_id (FK)    │   │                      │ priority        │   │
│ user_kind       │   │                      │ assigned_to     │   │
└─────────────────┘   │                      │ risk_suggestion │   │
                      │                      │ report_draft    │   │
                      │                      │ created_at      │   │
                      │                      │ closed_at       │   │
                      │ operator_user_id     └─────────────────┘   │
                      │ (FK)                                       │ case_id (FK)
                      │                                            │
┌─────────────────────▼───────────┐                 ┌─────────────▼─────────┐
│        audit_events             │                 │        alerts         │
│─────────────────────────────────│                 │───────────────────────│
│ id (PK)                         │                 │ alert_id (PK)         │
│ tenant_id (FK)                  │                 │ tenant_id (FK)        │
│ case_id (FK)                    │                 │ case_id (FK)          │
│ operator_user_id (FK)           │                 │ source                │
│ operator_kind                   │◄────┐           │ severity              │
│ action                          │     │           │ raw (JSONB)           │
│ target_type                     │     │           │ occurred_at           │
│ target_id                       │     │           └───────────────────────┘
│ result                          │     │
│ before_state (JSONB)            │     │           ┌───────────────────────┐
│ after_state (JSONB)             │     │           │       orders          │
│ created_at                      │     │           │───────────────────────│
└─────────────────────────────────┘     │           │ order_id (PK)         │
                                        │           │ case_id (FK)          │
                                        │           │ tenant_id (FK)        │
                                        │           │ account_no            │
┌───────────────────────┐               │           │ counterparty_no       │
│    case_reviews       │               │           │ amount                │
│───────────────────────│               │           │ currency              │
│ review_id (PK)        │               │           │ direction             │
│ case_id (FK)          │───────────────┤           │ data_source           │
│ tenant_id (FK)        │               │           │ booked_at             │
│ reviewer_user_id (FK) │               │           └───────────────────────┘
│ decision              │               │
│ comment               │               │           ┌───────────────────────┐
│ created_at            │               │           │      evidences        │
└───────────────────────┘               │           │───────────────────────│
                                        │           │ evidence_id (PK)      │
                                        │           │ case_id (FK)          │
┌───────────────────────┐               │           │ tenant_id (FK)        │
│     graph_nodes       │               │           │ source                │
│───────────────────────│               │           │ source_id             │
│ node_id (PK)          │───┐           │           │ source_system         │
│ case_id (FK)          │   │           │           │ content (JSONB)       │
│ tenant_id (FK)        │   │           │           │ review_status         │
│ kind                  │   │           │           │ reviewed_by           │
│ display_name          │   │           │           │ reviewed_at           │
│ props (JSONB)         │   │           │           └───────────────────────┘
└───────────────────────┘   │           │
                            │           │
┌───────────────────────┐   │           │
│     graph_edges       │   │           │
│───────────────────────│   │           │
│ edge_id (PK)          │   │ from_node_id / to_node_id
│ case_id (FK)          │   │ (FK)
│ tenant_id (FK)        │   │
│ from_node_id (FK)     │───┘
│ to_node_id (FK)       │───┘
│ kind                  │
│ props (JSONB)         │
└───────────────────────┘
```

### Agent DB (PostgreSQL :5433)

```
┌──────────────────────────┐
│      checkpoints         │
│──────────────────────────│
│ thread_id (PK)           │───┐
│ checkpoint_id (PK)       │   │
│ parent_id                │   │
│ checkpoint (JSONB)       │   │
│ metadata (JSONB)         │   │
│ created_at               │   │
└──────────────────────────┘   │ thread_id (FK)
                               │
┌──────────────────────────┐   │
│     conversations        │   │
│──────────────────────────│   │
│ conversation_id (PK)     │   │
│ thread_id (FK)           │───┘
│ case_id                  │
│ role                     │
│ content (TEXT)           │
│ tool_calls (JSONB)       │
│ created_at               │
└──────────────────────────┘

┌──────────────────────────────────┐
│  entity_merge_suggestions        │
│──────────────────────────────────│
│ suggestion_id (PK)               │
│ case_id                          │
│ node_ids (TEXT[])                │
│ merged_display_name              │
│ reason                           │
│ confidence                       │
│ review_status                    │
│ reviewed_by                      │
│ merge_executed                   │
│ created_at                       │
└──────────────────────────────────┘

┌──────────────────────────┐
│   task_records           │
│──────────────────────────│
│ task_id (PK)             │
│ case_id                  │
│ task_type                │
│ status                   │
│ input_params (JSONB)     │
│ output_result (JSONB)    │
│ error_message            │
│ started_at               │
│ completed_at             │
└──────────────────────────┘
```

---

## 🌊 LangGraph 执行流

### Chatbot Graph (完整版)

```
                          START
                            │
                            ▼
                   ┌────────────────┐
                   │  预处理节点     │
                   │  (1次LLM调用)  │
                   │                │
                   │  语言检测 +     │
                   │  意图识别 +     │
                   │  实体提取 +     │
                   │  路由判断      │
                   └────────┬───────┘
                            │
                   ┌────────▼────────┐
                   │ is_simple_query?│
                   └────────┬────────┘
                            │
            ┌───────────────┼───────────────┐
            │ YES                           │ NO
            │ (80%请求)                     │ (20%请求)
            ▼                               ▼
    ┌──────────────┐              ┌──────────────────┐
    │ 快速路径      │              │ 智能路由节点      │
    │ quick_mcp     │              │ (带缓存)         │
    │              │              │                  │
    │ 直接MCP调用   │              │ domain分类       │
    │ 无LLM推理    │              │ SOP选择         │
    └──────┬───────┘              └────────┬─────────┘
           │                               │
           │                               ▼
           │                      ┌──────────────────┐
           │                      │ MCP并行执行       │
           │                      │                  │
           │                      │ GetCase +        │
           │                      │ GetGraph +       │
           │                      │ GetEvidence      │
           │                      └────────┬─────────┘
           │                               │
           │                               ▼
           │                      ┌──────────────────┐
           │                      │ 记忆召回节点      │
           │                      │ (向量检索)       │
           │                      └────────┬─────────┘
           │                               │
           │                               ▼
           │                      ┌──────────────────┐
           │                      │ LLM推理节点       │
           │                      │ (1-2次LLM调用)   │
           │                      │                  │
           │                      │ 生成回复         │
           │                      └────────┬─────────┘
           │                               │
           └───────────────┬───────────────┘
                           │
                           ▼
                   ┌──────────────┐
                   │ 持久化节点    │
                   │              │
                   │ checkpoint + │
                   │ conversation │
                   └──────┬───────┘
                          │
                          ▼
                         END
```

### Graph Generation Graph (专用优化)

```
       START
         │
         ▼
┌─────────────────┐
│ 参数解析节点     │
│                 │
│ account_ids +   │
│ depth           │
└────────┬────────┘
         │
         ▼
┌─────────────────────┐
│ MCP并行扩展节点      │
│                     │
│ 对每个account_id:   │
│   expand_neighborhood│
│   (并行执行)         │
└────────┬────────────┘
         │
         ▼
┌─────────────────────┐
│ 图谱处理节点         │
│ (纯规则, 无LLM)     │
│                     │
│ • 计算风险分数      │
│ • 识别关键路径      │
│ • 提取统计信息      │
└────────┬────────────┘
         │
         ▼
┌─────────────────────┐
│ 渲染规约节点         │
│ (数据格式转换)       │
│                     │
│ • 节点坐标          │
│ • 边样式            │
│ • 高亮列表          │
└────────┬────────────┘
         │
         ▼
        END

响应时间: 1-2秒
Token消耗: 0
```

---

## 📊 性能优化对比

### v1.0 vs v2.0

```
场景: 简单查询 (查询案件摘要)

v1.0设计:
  START → 语言检测(LLM) → 意图识别(LLM) → 实体提取(LLM) →
  规则路由 → 向量路由 → LLM路由 → L1 SOP → L2 SOP → L3 SOP →
  MCP调用 → 格式化 → END
  
  节点数: 15个
  LLM调用: 3次
  响应时间: 5-8秒
  Token消耗: ~3K

v2.0优化:
  START → 预处理(1次LLM, 含路由判断) → 条件分支:
    if simple → MCP调用 → END
    
  节点数: 2个
  LLM调用: 0次 (缓存命中) / 1次 (缓存未命中)
  响应时间: <500ms
  Token消耗: 0 (缓存) / ~300 (首次)

提升:
  • 响应时间: 10倍提升
  • Token消耗: 100%节省 (缓存) / 90%节省 (首次)
  • 节点数: 87%减少
```

---

## 🔧 关键技术决策

### 1. 为什么选Go而不是Node.js做后端?

```
Go优势:
  ✅ 高性能 (原生并发, 低GC延迟)
  ✅ 类型安全 (编译期捕获错误)
  ✅ 部署简单 (单一二进制, 无依赖)
  ✅ gRPC原生支持 (Protobuf高效序列化)
  ✅ 成熟的企业级框架 (Kratos/go-kit)

Node.js劣势:
  ❌ 单线程瓶颈 (需cluster模式)
  ❌ 动态类型易出错
  ❌ npm依赖地狱
  ❌ GC不可控
```

### 2. 为什么用LangGraph而不是LangChain?

```
LangGraph优势:
  ✅ 状态机显式定义 (代码即流程图)
  ✅ Checkpoint持久化 (会话可恢复)
  ✅ 条件分支强大 (多路由优化)
  ✅ 工具编排灵活 (MCP标准)

LangChain劣势:
  ❌ Agent框架黑盒 (调试困难)
  ❌ 性能优化受限 (无法精细控制)
  ❌ 状态管理弱
```

### 3. 为什么双数据库 (Business DB + Agent DB)?

```
隔离理由:
  ✅ 故障隔离: Agent DB崩溃不影响业务数据
  ✅ 性能隔离: Agent高频写入不影响查询性能
  ✅ 安全隔离: Agent DB不暴露敏感业务数据
  ✅ 备份策略: Business DB高优先级, Agent DB可延迟
```

### 4. 为什么Neo4j而不是纯PostgreSQL存图?

```
Neo4j优势:
  ✅ 路径查询原生优化 (Cypher)
  ✅ 多跳关系查询高效 (MATCH (a)-[*1..5]->(b))
  ✅ 图算法库丰富 (PageRank, 社区发现)

PostgreSQL劣势:
  ❌ 递归CTE性能差
  ❌ 无原生图索引
  ❌ 查询语法复杂

双写策略:
  • PostgreSQL: 快速单点查询, 事务保证
  • Neo4j: 复杂关系查询, 路径发现
```

---

## 📈 监控指标仪表盘

```
┌──────────────────────────────────────────────────────────┐
│                   系统健康监控                             │
└──────────────────────────────────────────────────────────┘

API请求 (过去5分钟)
  ▁▂▃▅▇█▇▅▃▂▁  GET  /api/v1/cases         1,234 req/min
  ▁▂▃▄▅▆▇▆▅▄▃  POST /api/v1/alerts          234 req/min
  ▁▁▂▂▃▃▄▄▃▃▂  POST /copilot/chat            45 req/min

响应时间 P95
  [████████░░] GET  /api/v1/cases           120ms / 200ms
  [█████████░] POST /api/v1/alerts          150ms / 200ms
  [██████████] POST /copilot/chat         3,200ms / 5,000ms

错误率 (过去1小时)
  [█░░░░░░░░░] API 总错误率                  1.2% / 5%
  [██████░░░░] Agent调用超时                 6.5% / 10%

数据库连接池
  PostgreSQL (Business):  [████████░░] 80 / 100
  PostgreSQL (Agent):     [███░░░░░░░] 30 / 100
  Neo4j:                  [██░░░░░░░░] 20 / 100
  Redis:                  [█████░░░░░] 50 / 100

Redis缓存命中率
  [████████░░] case:{case_id}:basic         75%
  [██████████] role:{role_id}:permissions   95%
  [███████░░░] graph:{case_id}:nodes        65%

LLM Token消耗 (过去1小时)
  Input Tokens:   12,345  (~$0.15)
  Output Tokens:   4,567  (~$0.23)
  Total Cost:            ~$0.38

Agent任务队列
  Pending:     [█░░░░░░░░░]   5 tasks
  Running:     [███░░░░░░░]  15 tasks
  Completed:   ████████████  450 tasks (过去1小时)
  Failed:      [█░░░░░░░░░]   3 tasks
```

---

**面试展示建议**:

1. **打开这个文档**, 从系统全景图开始讲解
2. **画流程图** (告警接入 → Agent分析 → 人工审批)
3. **展示代码** (委托鉴权实现 + LangGraph优化)
4. **运行Demo** (灌告警 → 启动调查 → 看AI生成草稿 → MLRO审批)
5. **讲技术亮点** (DDD分层 + 多Graph优化 + 图数据双写 + 委托鉴权)

Good luck! 🚀
