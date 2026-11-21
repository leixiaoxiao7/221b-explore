# 221b-explore - AML Investigation Platform

香港 RegTech 公司 221b 的 AI 驱动反洗钱调查平台 Demo。

四个 Git 仓库，目录名不变。GitHub Project `221b-explore` 只把它们链在一起，不存文件。

| 仓库 | 内容 |
|---|---|
| `221b-explore` | 本目录里的 README、Makefile、docker-compose、docs、infra、scripts、deploy |
| `221b-go` | Go 后端。单独 clone，`go.mod` 在该仓库根目录 |
| `221b-web` | Vue 3 前端 |
| `221b-ai-agent` | Python Agent |

已有本地目录时不要覆盖。空目录用：

```bash
./scripts/clone-repos.sh
```

## 架构

```
┌──────────────────────────────────────────────────────────────────┐
│                    数据库集群 (目标平台)                           │
├─────────────┬─────────────┬─────────────┬──────────────────────┤
│ PostgreSQL  │   Neo4j     │   Redis     │     Redpanda         │
│   (OLTP)    │  (Graph)    │  (Cache)    │    (Stream)          │
│  案件/证据   │ 主体/资金链  │ 会话/去重    │   告警流/事件        │
└─────────────┴─────────────┴─────────────┴──────────────────────┘
       ▲              ▲             ▲              ▲
       │              │             │              │
       └──────────────┴─────────────┴──────────────┘
                          │
         ┌────────────────┴────────────────┐
         │         221b-go                 │
         │       (Backend: Go)             │
         │  HTTP(:8000) / gRPC(:9000)      │
         │  Agent门(:8100) / Ingest门      │
         │                                 │
         │  ┌──────────────────────────┐  │
         │  │   内存存储 (M0-M5)       │  │
         │  │   - CaseRepo            │  │
         │  │   - GraphRepo           │  │
         │  │   - EventStore          │  │
         │  │   (M6后迁移至PG/Neo4j)   │  │
         │  └──────────────────────────┘  │
         └────────────────┬────────────────┘
                          │
              ┌───────────┴───────────┐
              ▼                       ▼
    ┌─────────────────┐      ┌───────────────┐
    │ 221b-ai-agent   │      │   221b-web    │
    │   (Python)      │◄────►│    (Vue 3)    │
    │                 │ API  │  Vite + UI    │
    │  LangGraph +    │      │               │
    │  MCP Client     │      └───────────────┘
    │                 │
    │ ┌─────────────┐ │
    │ │ MCP Tools:  │ │
    │ │ • get_case  │ │──┐
    │ │ • expand_nb │ │  │
    │ │ • trace_$   │ │  │ 通过 Agent门(:8100)
    │ │ • radix_srch│ │  │ 使用委托Token访问
    │ │ • propose_$ │ │  │ → 读写数据库数据
    │ └─────────────┘ │  │
    │                 │  │
    │ ┌─────────────┐ │  │
    │ │Checkpointer │◄─┼──┘ thread_id = case_id
    │ │(存储会话)    │  │     存储在 PG (M6+)
    │ └─────────────┘  │     当前阶段内存实现
    └──────────────────┘
```

**关键数据流向**：

1. **告警摄入** → Kafka → `221b-go` → 内存存储(M0-M5) / PG(M6+)
2. **Agent调查** → `221b-ai-agent` 通过 MCP Tools 调用 `221b-go` Agent门 → **读写数据库**：
   - `get_case_brief`: 从 CaseRepo 读取案件、证据
   - `expand_neighborhood`: 从 GraphRepo 读取图数据
   - `trace_funds`: 在 GraphRepo 上执行资金路径查询
   - `radix_search`: 查询外部数据源���结果**写入 Evidence 表**
   - `propose_finding`: 提交调查结论，**写入 Case 表、更新状态机**
3. **会话持久化** → LangGraph Checkpointer → 内存(当前) / PG(M6+)
4. **实时推送** → `221b-ai-agent` → `/runs/{run_id}/events` → Hub → SSE → `221b-web`

## 技术栈

| 组件 | 技术 | 说明 | 端口 |
|-----|------|------|------|
| **Backend** | Go + Kratos v3 | HTTP、gRPC、Agent门、Ingest门 | :8000/:9000/:8100 |
| **Agent** | Python 3.11 + LangGraph | 通过MCP Tools与后端交互 | :7000 |
| **Web** | Vue 3 + Vite | 调查白板 | :5173 |
| **OLTP** | PostgreSQL 16 | 目标关系数据库 (M6+) | :5432 |
| **Graph** | Neo4j 5.13 | 目标图数据库 (M6+) | :7474/:7687 |
| **Cache** | Redis 7 | 目标缓存 (M6+) | :6379 |
| **Stream** | Redpanda | Kafka兼容消息队列 | :9092 |

**当前里程碑 (M0-M5)**：
- ✅ 后端使用**内存存储**（`internal/data/memory/`）
- ✅ Agent通过 **MCP Tools** 访问后端数据
- ✅ 所有数据操作经过 **biz层接口**（`CaseRepo`、`GraphRepo`、`EventStore`）
- 🔄 M6迁移至真实数据库，**接口签名不变**

## Agent 与数据库联动机制

### 1. MCP Tools 作为数据访问层

Agent通过5个MCP工具访问和修改数据库：

| 工具 | 数据库操作 | 事务保证 |
|------|----------|---------|
| `get_case_brief` | **读**: `CaseRepo.Get()` + `GraphRepo.CaseMembers()` | 只读，无事务 |
| `expand_neighborhood` | **读**: `GraphRepo.GetNode()` + `GraphRepo.Edges()` | 只读，无事务 |
| `trace_funds` | **读**: `GraphRepo.OutTransacted()` + DFS遍历 | 只读，无事务 |
| `radix_search` | **写**: `CaseRepo.Save()`添加证据 + `EventStore.Append()` | **✅ 事务内** |
| `propose_finding` | **写**: `CaseRepo.Save()`更新结论 + 状态机迁移 + `EventStore.Append()` | **✅ 事务内** |

### 2. 委托Token安全机制

```
┌─────────────────────────────────────────────────────────┐
│ 分析师 Alice 发起调查请求                                │
│   POST /v1/cases/case-2/investigate                     │
│   Authorization: Bearer <user_token>                    │
└──────────────────┬──────────────────────────────────────┘
                   ▼
         ┌─────────────────────┐
         │ 221b-go Backend     │
         │ copilot.Start()     │
         │  1. InTx: 改状态    │──┐ 写入内存/PG
         │  2. 签发委托Token   │  │ thread_id=case-2
         │  3. 调用 Agent      │◄─┘
         └──────────┬──────────┘
                    │ POST /runs
                    │ {delegated_token, mcp_url, ...}
                    ▼
         ┌─────────────────────┐
         │ 221b-ai-agent       │
         │ 收到委托Token:       │
         │  sub: alice         │
         │  act: agent-sim     │
         │  case_id: case-2    │──┐ 绑定单个案件
         │  run_id: run-abc    │◄─┘ 不能访问其他案件
         └──────────┬──────────┘
                    │ 执行 MCP Tools
                    │ Authorization: Bearer <delegated_token>
                    ▼
         ┌─────────────────────┐
         │ Agent门 (:8100)     │
         │ 校验委托Token:       │
         │  ✓ case_id 匹配     │
         │  ✓ run_id 匹配      │
         │  ✓ 在有效期内       │
         └──────────┬──────────┘
                    │ 调用 biz 层
                    ▼
         ┌─────────────────────┐
         │ biz → data → 数据库 │
         │ - CaseRepo.Get()    │
         │ - GraphRepo.Edges() │
         │ - EventStore.Append│
         └─────────────────────┘
```

### 3. 数据一致性保证

#### 写操作（事务内）
```go
// radix_search 工具调用示例
func (h *MCPHandler) RadixSearch(ctx context.Context, req SearchRequest) (*SearchResult, error) {
    // 1. 调用外部搜索
    hits, err := h.radixUC.Search(ctx, req)
    
    // 2. 在事务内写入证据
    return h.txManager.InTx(ctx, func(ctx context.Context) error {
        for _, hit := range hits {
            evidence := &model.Evidence{
                CaseID: req.CaseID,
                Kind:   "hit",
                RefID:  hit.SourceID,
                Status: "retrieved",
                // ...
            }
            // 写入 CaseRepo (内存/PG)
            h.caseRepo.Save(ctx, evidence)
        }
        // 写入审计事件 (内存/PG)
        h.eventStore.Append(ctx, &model.Event{
            Type: "agent.tool_called",
            // ...
        })
        // 同一事务提交
        return nil
    })
}
```

#### 图数据投影（异步但幂等）
```go
// Alert摄入后异步写入图数据
func (uc *AdlerUC) OpenOrAppend(ctx context.Context, alert model.Alert) (*model.CaseAck, error) {
    // 1. 事务内写入案件+证据
    ack, err := uc.txManager.InTx(ctx, func(ctx context.Context) error {
        // ... 写入 CaseRepo、AlertSeenRepo、EventStore
    })
    
    // 2. 事务提交后，异步投影到图库（幂等）
    go uc.projector.Project(context.Background(), alert, ack.CaseID)
    // → GraphRepo.UpsertNode() / UpsertEdge() / AddCaseMember()
    // → 内存(当前) / Neo4j(M6+)
    
    return ack, nil
}
```

### 4. LangGraph Checkpointer与数据库

**当前阶段(M0-M5)**：
```python
# 221b-ai-agent (暂未实现，M7)
# 内存Checkpointer
from langgraph.checkpoint.memory import MemorySaver

checkpointer = MemorySaver()
graph = create_graph(checkpointer=checkpointer)

# thread_id = case_id，跨多次调查复用会话
result = graph.invoke(
    {"question": "..."},
    config={"configurable": {"thread_id": "case-2"}}
)
```

**M6后迁移至PostgreSQL**：
```python
from langgraph.checkpoint.postgres import PostgresSaver

# 连接到221b-go同一个PG实例
checkpointer = PostgresSaver(
    conn_string="postgresql://b221:password@postgres:5432/221b"
)

# 会话状态持久化到PG的 checkpoints 表
# thread_id = case_id 保证案件调查的延续性
```

**Schema（M6参考）**：
```sql
-- LangGraph checkpointer 表
CREATE TABLE checkpoints (
    thread_id TEXT NOT NULL,      -- = case_id
    checkpoint_id TEXT NOT NULL,
    parent_id TEXT,
    checkpoint JSONB NOT NULL,    -- 会话状态
    metadata JSONB,
    created_at TIMESTAMPTZ DEFAULT now(),
    PRIMARY KEY (thread_id, checkpoint_id)
);

-- 与案件表关联
ALTER TABLE checkpoints 
    ADD CONSTRAINT fk_case 
    FOREIGN KEY (thread_id) 
    REFERENCES cases(case_id);
```

## 快速开始

### 1. 安装依赖

```bash
make setup
```

这会安装:
- Go 依赖 (`go mod download`)
- Python 依赖 (创建 venv + `pip install`)
- Node.js 依赖 (`npm install`)

### 2. 启动完整 Demo

```bash
make demo
```

这会启动:
- 数据库 (PostgreSQL, Neo4j, Redis, Redpanda)
- 后端镜像 (`:8000` HTTP, `:9000` gRPC, `:8100` Agent门)
- Agent 服务 (`:7000`)
- Web 前端 (`:5173`)

访问:
- **Web UI**: http://localhost:5173
- **Backend API**: http://localhost:8000
- **Agent API**: http://localhost:7000
- **Neo4j Browser**: http://localhost:7474 (neo4j / dev-password)

**本地开发**（不必构建镜像）：

```bash
make db-up         # 先启动数据库
make backend       # Terminal 1: Go 后端
make agent         # Terminal 2: Python Agent
make web           # Terminal 3: Vue 前端
```

### 3. 运行测试

```bash
make test
```

`221b-web` 没有测试脚本，`make test-web` 跑的是 `npm run build`。

### 4. 停止服务

```bash
make demo-down
```

---

## 开发指南

### 单独启动某个服务

```bash
# 仅启动数据库
make db-up

# 启动后端 (内存存储，不依赖数据库)
make backend

# 启动 Agent
make agent

# 启动 Web
make web
```

### 目录结构

```
221b-explore/
├── 221b-go/              # Go 后端
│   ├── api/b221/v1/      # Proto定义 + 生成的代码
│   ├── internal/
│   │   ├── biz/          # 领域模型 + UseCase + Repo接口
│   │   ├── data/         # Repo实现 (内存/PG/Neo4j)
│   │   ├── service/      # gRPC/HTTP服务
│   │   ├── server/       # HTTP/gRPC/Agent门
│   │   └── mcphandler/   # MCP Tools实现
│   └── cmd/
│       ├── b221/         # 主程序
│       ├── agent-sim/    # Agent模拟器
│       └── alert-sim/    # 告警生成器
├── 221b-ai-agent/        # Python Agent (M7)
│   ├── mcp_client.py     # MCP Tools客户端
│   └── langgraph_app.py  # LangGraph调查流程
├── 221b-web/             # Vue 3 前端
├── infra/                # 数据库初始化脚本
├── docs/                 # 文档
│   ├── 开发方案.md        # M0-M6 里程碑
│   ├── 测试方案.md        # 测试用例
│   └── 数据库方案.md      # PG/Neo4j Schema
└── scripts/              # 脚本
```

### 子项目说明

#### [221b-go](./221b-go/README.md)

Go 后端。HTTP 契约见 [221b-go/openapi.yaml](./221b-go/openapi.yaml)，proto 见 [221b-go/api/b221/v1/investigation.proto](./221b-go/api/b221/v1/investigation.proto)。

**关键模块**：
- `internal/biz/adler`: 案件管理（立案/并案/状态机）
- `internal/biz/observation`: 图数据投影、资金路径追踪
- `internal/biz/copilot`: Agent调度、证据闸门
- `internal/data/memory`: 内存存储实现（M0-M5）
- `internal/mcphandler`: 5个MCP工具实现

开发用 token: `221b-go/cmd/devtoken`。

#### [221b-ai-agent](./221b-ai-agent/README.md)

Python Agent。现在提供 `/health` 和 `/runs` 接口。LangGraph 和 MCP Tools 在 M7 接入。

**数据访问方式**：
- 通过 MCP SDK 连接 `221b-go` 的 Agent门 (`:8100/mcp`)
- 携带委托Token (`Authorization: Bearer <delegated_token>`)
- 调用5个工具 → 间接访问数据库

#### [221b-web](./221b-web/README.md)

Vue 3 调查白板：登录、案件列表、案件详情、事件流。API 根地址是 `VITE_API_BASE`，默认 `http://127.0.0.1:8000`。

---

## 里程碑进度

| 里程碑 | 状态 | 内容 | 数据库交互 |
|-------|------|------|----------|
| **M0** | ✅ | 骨架、Proto、Buf生成 | 无 |
| **M1** | ✅ | 领域核心、内存存储、Repo接口 | ✅ 内存CaseRepo/GraphRepo |
| **M2** | ✅ | Kafka摄入、Redpanda集成 | ✅ 写入内存存储 |
| **M3** | ✅ | 事件流、审计链、SSE | ✅ EventStore持久化 |
| **M4** | ✅ | Agent门、MCP、委托Token | ✅ MCP Tools读写数据库 |
| **M5** | ✅ | 状态机、四眼原则、Demo | ✅ 完整事务流 |
| **M6** | 🔄 | PG/Neo4j/Redis迁移 | 🔄 内存→真实数据库 |
| **M7** | 📋 | LangGraph + MCP完整实现 | 📋 Checkpointer→PG |

**当前架构正确性验证**：
- ✅ Agent通过MCP Tools访问数据 (已在M4实现)
- ✅ 委托Token绑定案件ID (防止跨案越权)
- ✅ 写操作在事务内 (radix_search、propose_finding)
- ✅ 会话管理机制 (thread_id = case_id)
- 🔄 Checkpointer持久化 (M7使用PG)

---

## 面试材料

演示步骤见 [docs/interview-demo.md](./docs/interview-demo.md)。

**技术亮点**：
- ✅ **四个仓库**：公共文件、Go、Web、Agent 分开 pull；Project `221b-explore` 只做聚合
- ✅ **Kratos分层**：service / biz / data，依赖反转
- ✅ **MCP协议**：Agent通过标准化工具访问数据
- ✅ **委托认证**：双主体JWT，案件级别权限隔离
- ✅ **事务保证**：写操作原子性，审计事件同事务
- ✅ **会话持久化**：LangGraph Checkpointer → PG
- 🔄 **渐进式架构**：内存 → PG/Neo4j，接口不变

---

## 开发规范

### Go 后端

详见 [221b-go/CLAUDE.md](./221b-go/CLAUDE.md) 和 [221b-go/AGENTS.md](./221b-go/AGENTS.md)。

**核心原则**：
- `biz` 层不依赖 `data`、`api`、`server`
- Repo接口在 `biz` 声明，在 `data` 实现
- 事务边界在 `biz` UseCase 里控制

### Git 提交

```bash
git commit -m "feat(backend): add trace API"
git commit -m "fix(agent): handle timeout error"
git commit -m "docs: update architecture diagram"
```

### 测试

```bash
make test-backend
make test-agent
make test-web
```

---

## 常见问题

### Q: Agent如何访问数据库?

**A**: Agent **不直接连接数据库**，而是通过 MCP Tools 调用 `221b-go` 的 Agent门，间接访问：

```
Agent → MCP Client → HTTP(:8100/mcp) → mcphandler → biz → data → 数据库
```

优势：
- ✅ 统一的事务管理（biz层控制）
- ✅ 统一的权限校验（委托Token）
- ✅ 统一的审计日志（agent.tool_called事件）
- ✅ Agent无需配置数据库连接

### Q: 如何重置数据库?

```bash
make db-reset
```

命名卷不会被这条命令删掉。要连数据一起清掉，用 `make clean-all`。

### Q: 如何查看日志?

```bash
docker-compose logs -f backend
docker-compose logs -f agent
```

### Q: 如何修改配置?

- **Backend**: 编辑 `221b-go/configs/config.yaml`
  ```yaml
  agent:
    endpoint: http://127.0.0.1:7000  # Agent服务地址
    timeout: 3s
  ```
- **Agent**: 复制 `221b-ai-agent/.env.example` 为 `.env`
  ```bash
  MCP_URL=http://localhost:8100/mcp
  BACKEND_URL=http://localhost:8000
  ```
- **Web**: `VITE_API_BASE`，或 `221b-web/.env.local`

### Q: M6迁移会影响Agent吗?

**A**: **不影响**。Agent只依赖MCP Tools的HTTP契约，后端存储从内存切换到PG/Neo4j时：
- ✅ MCP工具接口不变
- ✅ 委托Token机制不变
- ✅ 事务语义不变
- 🔄 性能和扩展性提升

---

## License

MIT

## 参考文档

- **开发方案**: [221b-go/opus-5.5-complete.md](./221b-go/opus-5.5-complete.md) - 完整M0-M6实施计划
- **数据库方案**: [docs/数据库方案.md](./docs/数据库方案.md) - PG/Neo4j Schema和迁移策略
- **221b-go**: `git@github.com:leixiaoxiao7/221b-go.git`（独立仓库，源码不在本仓库里）

---

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
