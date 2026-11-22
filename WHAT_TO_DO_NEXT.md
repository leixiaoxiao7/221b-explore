# 🎯 接下来做什么 - 具体任务清单

> 📌 配合 `START_HERE.md` 使用

---

## 📊 当前进度总览

```
已完成 ████████░░  80%

✅ 完成的模块:
  - Go 后端核心逻辑 (内存存储)
  - Vue 3 前端 (完整功能)
  - agent-sim 模拟器
  - 数据库集群部署
  - 种子数据脚本

🔄 进行中:
  - Go 连接真实数据库
  - Python Agent 开发

⏳ 待完成:
  - Agent Database 配置
  - 全链路集成测试
```

---

## 🚀 任务1: Go 后端接入数据库 (2-3小时)

### 目标
将 `221b-go` 从内存存储切换到 PostgreSQL + Neo4j

### 当前状态
- ✅ 所有接口已在 `internal/biz/` 定义好
- ✅ 内存实现在 `internal/data/memory/` 可参考
- ✅ 数据库已运行并有种子数据
- ⚠️ 缺少 PG 和 Neo4j 的 `data` 层实现

### 具体步骤

#### 1.1 实现 PostgreSQL CaseRepo (60分钟)

**文件**: `221b-go/internal/data/pg_case.go` (新建)

**任务**:
```go
// 实现接口: internal/biz/adler/repository.go
type CaseRepo interface {
    FindOpenByKey(ctx, tenant, caseKey) (*model.Case, error)
    Get(ctx, tenant, caseID) (*model.Case, error)
    Save(ctx, *model.Case, expectedVersion int64) error
    List(ctx, tenant, state, pageSize, token) ([]model.Case, string, error)
}
```

**参考**:
- Schema: `数据库方案.md` § 3.1.1 (cases 表)
- 连接信息: `make info` 查看
- 内存版本: `internal/data/memory/case.go`

**测试**:
```bash
# 运行 case 相关测试
go test -v ./internal/data/... -run TestPGCaseRepo
```

#### 1.2 实现 Neo4j GraphRepo (60分钟)

**文件**: `221b-go/internal/data/neo4j_graph.go` (新建)

**任务**:
```go
// 实现接口: internal/biz/observation/repository.go
type GraphRepo interface {
    UpsertNode(ctx, tenant, model.Node) error
    UpsertEdge(ctx, tenant, model.Edge) (created bool, err error)
    AddCaseMember(ctx, tenant, caseID, nodeID) (added bool, err error)
    CasesOfNode(ctx, tenant, nodeID) ([]string, error)
    // ... 其他方法
}
```

**参考**:
- Schema: `数据库方案.md` § 3.2 (Neo4j 节点和关系)
- Neo4j Go Driver: `github.com/neo4j/neo4j-go-driver/v5`
- 内存版本: `internal/data/memory/graph.go`

**Cypher 查询示例**:
```cypher
// 创建节点
MERGE (n:Subject {id: $id})
SET n.kind = $kind, n.label = $label

// 创建关系
MATCH (a {id: $from}), (b {id: $to})
CREATE (a)-[:TRANSACTED {txn_id: $txnId, amount: $amount}]->(b)
```

#### 1.3 实现 EventStore PG 版本 (30分钟)

**文件**: `221b-go/internal/data/pg_events.go` (新建)

**任务**:
```go
// 实现接口: internal/biz/casefeed/store.go
type EventStore interface {
    Append(ctx, *model.Event) error
    ListAfter(ctx, tenant, caseID, afterSeq int64, limit) ([]model.Event, error)
    ListAll(ctx, tenant, caseID) ([]model.Event, error)
}
```

**参考**:
- Schema: `数据库方案.md` § 3.1.4 (case_events 表)
- 哈希链逻辑: `internal/data/memory/events.go`

#### 1.4 配置切换 (15分钟)

**文件**: `221b-go/internal/data/data.go`

**修改**:
```go
// 添加数据库客户端
type Data struct {
    db    *sql.DB           // PostgreSQL
    neo   neo4j.Driver      // Neo4j
    redis *redis.Client     // Redis
    // ... 现有字段
}

// 修改 NewData() 连接真实数据库
func NewData(c *conf.Data, logger log.Logger) (*Data, func(), error) {
    // 连接 PostgreSQL
    db, err := sql.Open("postgres", c.Database.Source)
    
    // 连接 Neo4j
    neo, err := neo4j.NewDriver(c.Neo4j.Uri, 
        neo4j.BasicAuth(c.Neo4j.Username, c.Neo4j.Password, ""))
    
    // ...
}
```

**测试**:
```bash
# 运行完整测试套件
go test -v ./...

# 验证数据库连接
go run ./cmd/b221 -conf ./configs
# 查看日志确认连接成功
```

### 验收标准

- [ ] 灌入告警后，数据存在 PostgreSQL `cases` 表
- [ ] 图数据存在 Neo4j，可以用 Cypher 查询
- [ ] 事件存在 `case_events` 表，哈希链正确
- [ ] 重启后端，数据仍然存在（持久化成功）
- [ ] 所有测试通过: `go test ./...`

---

## 🤖 任务2: Python Agent 开发 (2-3小时)

### 目标
实现真正的 LangGraph Agent，替换 `agent-sim`

### 当前状态
- ✅ agent-sim 已定义行为规范
- ✅ Agent Database (:5433) 已就绪
- ⚠️ 需要新建 Python 项目

### 具体步骤

#### 2.1 项目初始化 (15分钟)

**目录**: `221b-ai-agent/` (新建，与 221b-go 平级)

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore
mkdir 221b-ai-agent
cd 221b-ai-agent

# 创建项目结构
mkdir -p src/agent src/mcp src/tools tests
touch README.md requirements.txt .env
```

**requirements.txt**:
```
langgraph>=0.2.0
langchain>=0.3.0
langchain-mcp-adapters>=0.1.0
httpx>=0.27.0
pydantic>=2.0.0
python-dotenv>=1.0.0
```

**安装**:
```bash
python -m venv venv
source venv/bin/activate
pip install -r requirements.txt
```

#### 2.2 实现 MCP 客户端 (45分钟)

**文件**: `src/mcp/client.py`

**任务**:
- 连接到 Go 的 Agent 门 (:8100/mcp)
- 实现 Bearer Token 认证
- 封装 5 个 MCP 工具调用

**工具列表** (必须与 Go 后端一致):
1. `get_case_brief` - 获取案件摘要
2. `expand_neighborhood` - 扩展图邻域
3. `trace_funds` - 资金追踪
4. `radix_search` - 外部检索
5. `propose_finding` - 提交调查结论

**参考**:
- Go 端工具定义: `221b-go/internal/mcphandler/tools.go`
- agent-sim 行为: `221b-go/opus-5.5-complete.md` § 7

**示例代码**:
```python
from langchain_mcp_adapters import MCPClient

class B221MCPClient:
    def __init__(self, mcp_url: str, token: str):
        self.client = MCPClient(
            url=mcp_url,
            headers={"Authorization": f"Bearer {token}"}
        )
    
    async def get_case_brief(self, case_id: str):
        return await self.client.call_tool(
            "get_case_brief",
            {"case_id": case_id}
        )
    
    # ... 其他工具
```

#### 2.3 实现 LangGraph Agent (60分钟)

**文件**: `src/agent/investigator.py`

**任务**:
- 定义调查流程 (StateGraph)
- 实现工具调用逻辑
- 处理证据闸门反馈（finding 被拒时重试）

**流程**:
```
开始 → 获取案件 → 分析交易 → 检索外源 → 生成结论 → 提交
                                              ↓ (拒绝)
                                          修正 ← 
```

**示例代码**:
```python
from langgraph.graph import StateGraph

class InvestigatorAgent:
    def __init__(self, mcp_client, checkpointer):
        self.mcp = mcp_client
        self.checkpointer = checkpointer
        
        # 定义状态图
        workflow = StateGraph(AgentState)
        workflow.add_node("get_case", self.get_case_node)
        workflow.add_node("trace_funds", self.trace_funds_node)
        workflow.add_node("search_radix", self.search_radix_node)
        workflow.add_node("propose", self.propose_node)
        
        # 定义转换
        workflow.add_edge("get_case", "trace_funds")
        workflow.add_edge("trace_funds", "search_radix")
        workflow.add_edge("search_radix", "propose")
        workflow.add_conditional_edges(
            "propose",
            self.check_proposal,
            {"accepted": END, "rejected": "propose"}
        )
        
        self.app = workflow.compile()
```

#### 2.4 实现 Checkpointer (30分钟)

**文件**: `src/agent/checkpointer.py`

**任务**:
- 连接 Agent Database (:5433)
- 实现 LangGraph Checkpointer 接口
- 使用 `thread_id = case_id` 作为会话标识

**连接信息**:
```python
DB_CONFIG = {
    "host": "localhost",
    "port": 5433,
    "database": "b221_agent",
    "user": "b221agent",
    "password": "agent_dev_pwd"
}
```

**参考**:
- Schema: `数据库方案.md` § 3.3.1 (langgraph_checkpoints)

#### 2.5 实现 HTTP 服务 (30分钟)

**文件**: `src/main.py`

**任务**:
- 监听 :7000 (替换 agent-sim)
- 实现 `POST /runs` 接口
- 接收 Go 后端的调查请求

**接口规范** (与 agent-sim 一致):

**请求**:
```json
POST http://127.0.0.1:7000/runs
{
  "run_id": "run-123",
  "thread_id": "case-2",
  "case_id": "case-2",
  "question": "",
  "delegated_token": "eyJ...",
  "mcp_url": "http://127.0.0.1:8100/mcp",
  "events_url": "http://127.0.0.1:8100/internal/v1/runs/run-123/events"
}
```

**响应**: `202 Accepted`

**示例代码**:
```python
from fastapi import FastAPI
import asyncio

app = FastAPI()

@app.post("/runs")
async def start_investigation(req: RunRequest):
    # 后台启动 agent
    asyncio.create_task(run_investigation(req))
    return {"status": "accepted"}

async def run_investigation(req: RunRequest):
    # 推送 run.started 事件
    await push_event(req.events_url, "agent.run_started", ...)
    
    # 运行 LangGraph agent
    mcp = B221MCPClient(req.mcp_url, req.delegated_token)
    agent = InvestigatorAgent(mcp, checkpointer)
    
    result = await agent.run(req.case_id, req.thread_id)
    
    # 推送 run.finished 事件
    await push_event(req.events_url, "agent.run_finished", ...)
```

### 验收标准

- [ ] Agent 能接收 Go 后端的调查请求
- [ ] 成功调用所有 5 个 MCP 工具
- [ ] Finding 被拒绝后能修正重试
- [ ] 状态保存在 Agent Database
- [ ] 前端能看到完整事件流
- [ ] 完整调查流程耗时 < 30 秒

---

## 🧪 任务3: 集成测试 (1小时)

### 端到端测试流程

```bash
# 1. 启动所有服务
cd 221b-explore
make dev  # 数据库

cd 221b-go
go run ./cmd/b221 -conf ./configs  # 后端

cd 221b-ai-agent
python src/main.py  # Python Agent

cd 221b-web
npm run dev  # 前端

# 2. 执行完整流程
# 浏览器操作:
# - 登录 Ingest → 灌告警
# - 登录 Alice → 开始调查
# - 观察事件流
# - 提交复核
# - 登录 Bob → 批准

# 3. 验证数据持久化
psql -h localhost -p 5432 -U b221user -d b221_business \
  -c "SELECT * FROM cases;"

cypher-shell -a bolt://localhost:7687 -u neo4j -p b221graph \
  "MATCH (n) RETURN count(n);"

# 4. 验证 Agent 状态
psql -h localhost -p 5433 -U b221agent -d b221_agent \
  -c "SELECT * FROM langgraph_checkpoints;"
```

### 测试检查清单

#### 基础功能
- [ ] 健康检查: `curl http://127.0.0.1:8000/healthz`
- [ ] 登录成功: 前端显示用户信息
- [ ] 案件列表: 显示已灌入的案件
- [ ] 图数据: 节点和边正确显示

#### 调查流程
- [ ] 点击"开始调查"成功启动
- [ ] EventFeed 显示 tool_called 事件
- [ ] 看到 finding.rejected (金额错误)
- [ ] 看到修正后的 finding.accepted
- [ ] 案件状态变为 PENDING_REVIEW

#### 复核流程
- [ ] Alice 提交 STR 建议
- [ ] Alice 尝试批准 → 四眼错误
- [ ] Bob 批准成功 → CLOSED_STR
- [ ] 审计验证: ok=true

#### 数据持久化
- [ ] 重启 Go 后端，数据仍在
- [ ] PostgreSQL 有案件、证据、事件
- [ ] Neo4j 有节点、边、案件成员
- [ ] Agent DB 有 checkpoint 记录

---

## 📋 优先级排序

**如果时间紧张，按这个顺序做：**

1. ⭐⭐⭐ **必须**: PostgreSQL CaseRepo (任务1.1)
2. ⭐⭐⭐ **必须**: Neo4j GraphRepo (任务1.2)
3. ⭐⭐ **重要**: Python Agent 基础框架 (任务2.1-2.3)
4. ⭐⭐ **重要**: Agent HTTP 服务 (任务2.5)
5. ⭐ **可选**: Checkpointer 持久化 (任务2.4)
6. ⭐ **可选**: EventStore PG (任务1.3) - 可以先用内存版本

---

## 🎯 最小可行产品 (MVP)

**目标**: 2小时内让完整流程跑通

**范围**:
- ✅ Go 连接 PostgreSQL (cases 表)
- ✅ Go 连接 Neo4j (基础图操作)
- ✅ Python Agent 调用 MCP 工具
- ✅ 前端看到完整事件流
- ⚠️ 可以用内存 EventStore
- ⚠️ Agent 状态可以不持久化

**验收**: 
- Alice 灌告警 → 开始调查 → 看到 finding → 提交复核 → Bob 批准

---

## 📞 获取帮助

**遇到问题？查这些文档：**

| 问题类型 | 查看文档 |
|---------|---------|
| Go 接口定义 | `221b-go/internal/biz/*/repository.go` |
| 数据库 Schema | `数据库方案.md` |
| MCP 工具规范 | `221b-go/opus-5.5-complete.md` § 6 M4 |
| 前端 API 调用 | `221b-web/src/api.js` |
| Agent 行为 | `221b-go/cmd/agent-sim/main.go` |

**调试命令**:
```bash
# 查看数据库数据
make psql    # PostgreSQL
make cypher  # Neo4j

# 查看日志
docker-compose logs -f postgres
docker-compose logs -f neo4j

# 测试 API
curl -H "Authorization: Bearer $TOKEN" \
  http://127.0.0.1:8000/v1/cases
```

---

**准备好了？回到 `START_HERE.md` 开始第1小时的任务！** 🚀
