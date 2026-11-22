# 221b 项目实施时间线

> **核心原则**：Agent 优先，数据库并行，分层解耦

---

## 📅 时间线总览

```
Day 1-2: 搭建基础设施 + Agent 开发
Day 3-4: Agent 调通 + 数据库接入
Day 5: 集成测试 + Demo 准备
```

---

## 🎯 阶段划分

### ✅ 已完成（M0-M5）

**221b-go (Go 后端)**:
- ✅ M0: Kratos 骨架、Proto 定义、Wire 依赖注入
- ✅ M1: 核心业务逻辑（adler, observation, radix）
- ✅ M2: Kafka 摄入（kfake 测试通过）
- ✅ M3: 事件流 + 审计链 + WatchCase SSE
- ✅ M4: Agent 门 + MCP Tools（5个工具）
- ✅ M5: 状态机 + 四眼原则

**数据存储**:
- ✅ 内存实现（`internal/data/memory/`）
- ✅ 所有 biz 层通过 Repo 接口工作

---

## 🚀 接下来做什么（按顺序）

### **阶段 1: 数据库集群搭建**（2小时）

**时间**: 立即开始
**负责**: 你 + Grok 4.7

#### 1.1 启动 Business Database（Go 后端专用）

```bash
# 位置: 221b-explore/deploy/
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/deploy

# 启动数据库集群
docker-compose up -d

# 等待健康检查
docker-compose ps
```

**包含服务**:
- PostgreSQL 14 (`:5432`) - 业务数据
- Neo4j 5.15 (`:7474/:7687`) - 图数据
- Redis 7 (`:6379`) - 缓存
- Redpanda (`:9092`) - 消息队列

#### 1.2 注入种子数据

```bash
# 执行全量种子数据注入
./scripts/seed-full-data.sh
```

**验证**:
```bash
# PostgreSQL: 3个演示案件
docker exec b221-postgres psql -U b221 -d 221b -c "SELECT case_id, status FROM cases;"

# Neo4j: 图谱数据
open http://localhost:7474  # neo4j / dev-password
# 执行: MATCH (n)-[r]-(m) WHERE n.case_id='case-demo-002' RETURN n,r,m

# Redis: 会话和缓存
docker exec b221-redis redis-cli KEYS '*'
```

**DoD**:
- ✅ 4 个容器全部 healthy
- ✅ PostgreSQL 有 3 个案件、11 个主体、11 笔交易
- ✅ Neo4j 有完整图谱网络
- ✅ Redis 有会话和去重键

---

### **阶段 2: Agent 数据库搭建**（1小时）

**时间**: 与阶段 1 并行或紧随其后
**位置**: `221b-ai-agent/`

#### 2.1 创建 Agent Database 配置

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-ai-agent

# 创建 deploy 目录
mkdir -p deploy/db
```

#### 2.2 生成 Agent Schema

创建 `deploy/db/agent-schema.sql`:

```sql
-- Agent 专属数据库 Schema
-- 存储: 会话历史、SOP、动作知识库、用户画像

-- 会话历史 (LangGraph Checkpointer)
CREATE TABLE checkpoints (
    thread_id TEXT NOT NULL,
    checkpoint_id TEXT NOT NULL,
    parent_id TEXT,
    checkpoint JSONB NOT NULL,
    metadata JSONB,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    PRIMARY KEY (thread_id, checkpoint_id)
);
CREATE INDEX idx_checkpoints_thread ON checkpoints(thread_id, created_at DESC);

-- 对话历史
CREATE TABLE conversations (
    conversation_id TEXT PRIMARY KEY,
    case_id TEXT NOT NULL,
    thread_id TEXT NOT NULL,
    role TEXT NOT NULL CHECK (role IN ('human', 'assistant', 'system', 'tool')),
    content TEXT NOT NULL,
    tool_calls JSONB,
    created_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX idx_conversations_case ON conversations(case_id, created_at);

-- SOP 模板
CREATE TABLE sop_templates (
    sop_id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    category TEXT NOT NULL,
    version INTEGER DEFAULT 1,
    trigger_conditions JSONB,
    investigation_steps JSONB,
    decision_tree JSONB,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    is_active BOOLEAN DEFAULT TRUE,
    UNIQUE(name, version)
);
CREATE INDEX idx_sop_category ON sop_templates(category, is_active);

-- 动作知识库
CREATE TABLE action_knowledge (
    action_id TEXT PRIMARY KEY,
    problem_type TEXT NOT NULL,
    tool_name TEXT NOT NULL,
    tool_params JSONB,
    usage_count INTEGER DEFAULT 0,
    success_count INTEGER DEFAULT 0,
    confidence_score NUMERIC(3,2),
    last_used_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    UNIQUE(problem_type, tool_name, tool_params)
);
CREATE INDEX idx_action_kb_problem ON action_knowledge(problem_type, confidence_score DESC);

-- 用户画像
CREATE TABLE user_profiles (
    user_id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL,
    preferred_language TEXT DEFAULT 'zh',
    investigation_style TEXT,
    total_cases_handled INTEGER DEFAULT 0,
    specialization TEXT[],
    agent_interactions JSONB,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- 调查记忆
CREATE TABLE investigation_memory (
    memory_id TEXT PRIMARY KEY,
    case_id TEXT NOT NULL,
    thread_id TEXT NOT NULL,
    memory_type TEXT NOT NULL CHECK (memory_type IN ('fact', 'hypothesis', 'todo', 'decision')),
    content TEXT NOT NULL,
    source TEXT,
    confidence NUMERIC(3,2),
    is_confirmed BOOLEAN DEFAULT FALSE,
    confirmed_by TEXT,
    created_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX idx_memory_case ON investigation_memory(case_id, created_at);
```

#### 2.3 Docker Compose (Agent Database)

创建 `deploy/docker-compose-agent.yaml`:

```yaml
version: '3.8'

services:
  postgres-agent:
    image: postgres:14
    container_name: 221b-agent-postgres
    environment:
      POSTGRES_USER: agent
      POSTGRES_PASSWORD: agent-password
      POSTGRES_DB: 221b_agent
    ports:
      - "5433:5432"  # 避免与业务库冲突
    volumes:
      - agent_pg_data:/var/lib/postgresql/data
      - ./db/agent-schema.sql:/docker-entrypoint-initdb.d/01-schema.sql
    healthcheck:
      test: ["CMD", "pg_isready", "-U", "agent"]
      interval: 10s
      timeout: 5s
      retries: 5

volumes:
  agent_pg_data:
```

#### 2.4 启动 Agent Database

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-ai-agent/deploy

docker-compose -f docker-compose-agent.yaml up -d

# 验证
docker exec 221b-agent-postgres psql -U agent -d 221b_agent -c "\dt"
```

**DoD**:
- ✅ Agent PostgreSQL 运行在 `:5433`
- ✅ 有 6 张表：checkpoints, conversations, sop_templates, action_knowledge, user_profiles, investigation_memory
- ✅ 与 Business Database (`:5432`) 隔离

---

### **阶段 3: Agent 开发**（4-6小时）

**时间**: 阶段 2 完成后立即开始
**位置**: `221b-ai-agent/`

#### 3.1 开发 Agent 核心（3小时）

**文件结构**:
```
221b-ai-agent/
├── agent.py              # LangGraph workflow
├── config.py             # 配置（双数据库连接）
├── mcp_client.py         # MCP 工具封装
├── server.py             # FastAPI 服务器
├── database.py           # Agent DB 访问
├── knowledge_base.py     # SOP + 动作知识库
└── requirements.txt
```

**config.py**:
```python
from pydantic_settings import BaseSettings

class Settings(BaseSettings):
    # Go 后端 MCP
    go_backend_url: str = "http://localhost:8000"
    mcp_endpoint: str = "http://localhost:8100/mcp"
    
    # Agent Database
    agent_db_url: str = "postgresql://agent:agent-password@localhost:5433/221b_agent"
    
    # LLM
    anthropic_api_key: str
    model: str = "claude-sonnet-4-20250514"
    
    class Config:
        env_file = ".env"

settings = Settings()
```

**agent.py**:
```python
from langgraph.graph import StateGraph
from langgraph.checkpoint.postgres import PostgresSaver
from langchain_anthropic import ChatAnthropic

from config import settings
from mcp_client import get_mcp_tools
from database import AgentDatabase

# Agent DB 连接
agent_db = AgentDatabase(settings.agent_db_url)

# Checkpointer (会话持久化到 Agent DB)
checkpointer = PostgresSaver(settings.agent_db_url)

# LLM
llm = ChatAnthropic(
    api_key=settings.anthropic_api_key,
    model=settings.model
)

# MCP 工具（访问 Business DB）
mcp_tools = get_mcp_tools(settings.mcp_endpoint)
llm_with_tools = llm.bind_tools(mcp_tools)

# LangGraph State
class InvestigationState(TypedDict):
    case_id: str
    messages: list
    investigation_plan: Optional[str]
    findings: list
    next_action: Optional[str]

# Graph 定义
workflow = StateGraph(InvestigationState)

def plan_investigation(state: InvestigationState):
    """从 Agent DB 查询 SOP，生成调查计划"""
    case_id = state["case_id"]
    
    # 1. 从 Agent DB 查询用户画像
    user_profile = agent_db.get_user_profile(state.get("analyst_uid"))
    
    # 2. 从 Agent DB 查询适用的 SOP
    sop = agent_db.get_sop_template(category='money_laundering')
    
    # 3. 生成调查计划
    plan = llm.invoke(f"根据 SOP: {sop}，生成调查计划...")
    
    return {"investigation_plan": plan}

def execute_tools(state: InvestigationState):
    """执行 MCP 工具（读写 Business DB）"""
    messages = state["messages"]
    response = llm_with_tools.invoke(messages)
    
    # 工具调用结果写入 Business DB（通过 MCP）
    tool_results = []
    for tool_call in response.tool_calls:
        result = execute_mcp_tool(tool_call)
        tool_results.append(result)
    
    # 记录到 Agent DB（调查记忆）
    agent_db.save_investigation_memory(
        case_id=state["case_id"],
        memory_type='fact',
        content=f"Found {len(tool_results)} pieces of evidence",
        source='mcp_tools'
    )
    
    return {"findings": tool_results}

# 构建 Graph
workflow.add_node("plan", plan_investigation)
workflow.add_node("execute", execute_tools)
workflow.set_entry_point("plan")
workflow.add_edge("plan", "execute")

app = workflow.compile(checkpointer=checkpointer)
```

**database.py** (Agent DB 访问):
```python
import asyncpg
from typing import Optional, List, Dict

class AgentDatabase:
    def __init__(self, db_url: str):
        self.db_url = db_url
        self.pool = None
    
    async def connect(self):
        self.pool = await asyncpg.create_pool(self.db_url)
    
    async def get_sop_template(self, category: str) -> Dict:
        """从 Agent DB 查询 SOP 模板"""
        async with self.pool.acquire() as conn:
            row = await conn.fetchrow("""
                SELECT sop_id, name, investigation_steps, decision_tree
                FROM sop_templates
                WHERE category = $1 AND is_active = TRUE
                ORDER BY version DESC
                LIMIT 1
            """, category)
            return dict(row) if row else None
    
    async def save_investigation_memory(self, case_id: str, memory_type: str, 
                                       content: str, source: str):
        """保存调查记忆到 Agent DB"""
        async with self.pool.acquire() as conn:
            await conn.execute("""
                INSERT INTO investigation_memory 
                (memory_id, case_id, thread_id, memory_type, content, source, created_at)
                VALUES (gen_random_uuid()::text, $1, $1, $2, $3, $4, NOW())
            """, case_id, memory_type, content, source)
    
    async def get_user_profile(self, user_id: str) -> Dict:
        """查询用户画像"""
        async with self.pool.acquire() as conn:
            row = await conn.fetchrow("""
                SELECT * FROM user_profiles WHERE user_id = $1
            """, user_id)
            return dict(row) if row else {}
    
    async def update_action_knowledge(self, problem_type: str, tool_name: str, 
                                     success: bool):
        """更新动作知识库（Agent 学习）"""
        async with self.pool.acquire() as conn:
            await conn.execute("""
                INSERT INTO action_knowledge 
                (action_id, problem_type, tool_name, usage_count, success_count, created_at)
                VALUES (gen_random_uuid()::text, $1, $2, 1, $3::int, NOW())
                ON CONFLICT (problem_type, tool_name, tool_params)
                DO UPDATE SET 
                    usage_count = action_knowledge.usage_count + 1,
                    success_count = action_knowledge.success_count + $3::int,
                    last_used_at = NOW()
            """, problem_type, tool_name, 1 if success else 0)
```

**server.py** (FastAPI):
```python
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel

from agent import app as agent_app, agent_db
from config import settings

app = FastAPI(title="221b AI Agent")

class InvestigationRequest(BaseModel):
    case_id: str
    analyst_uid: str
    question: Optional[str] = None

@app.on_event("startup")
async def startup():
    await agent_db.connect()

@app.post("/investigate")
async def investigate(req: InvestigationRequest):
    """启动调查"""
    config = {
        "configurable": {"thread_id": req.case_id}
    }
    
    initial_state = {
        "case_id": req.case_id,
        "analyst_uid": req.analyst_uid,
        "messages": [{"role": "human", "content": req.question or "开始调查"}]
    }
    
    # 执行 Agent
    result = await agent_app.ainvoke(initial_state, config)
    
    return {
        "case_id": req.case_id,
        "status": "completed",
        "findings": result["findings"],
        "investigation_plan": result["investigation_plan"]
    }

@app.get("/health")
async def health():
    return {"status": "healthy"}
```

#### 3.2 集成测试（1小时）

```bash
# Terminal 1: 启动 Go 后端
cd 221b-go
go run ./cmd/b221 -conf ./configs

# Terminal 2: 启动 Agent
cd 221b-ai-agent
source venv/bin/activate
uvicorn server:app --host 0.0.0.0 --port 7000

# Terminal 3: 测试
curl -X POST http://localhost:7000/investigate \
  -H "Content-Type: application/json" \
  -d '{
    "case_id": "case-demo-002",
    "analyst_uid": "alice",
    "question": "调查这个跨境洗钱案件"
  }'
```

**验证数据流**:
```sql
-- Agent DB: 查看会话历史
docker exec 221b-agent-postgres psql -U agent -d 221b_agent -c \
  "SELECT checkpoint_id, created_at FROM checkpoints WHERE thread_id='case-demo-002';"

-- Agent DB: 查看调查记忆
docker exec 221b-agent-postgres psql -U agent -d 221b_agent -c \
  "SELECT memory_type, content FROM investigation_memory WHERE case_id='case-demo-002';"

-- Business DB: 查看 Agent 写入的证据（通过 MCP）
docker exec b221-postgres psql -U b221 -d 221b -c \
  "SELECT evidence_id, kind, title FROM evidence WHERE case_id='case-demo-002' ORDER BY created_at DESC LIMIT 5;"
```

**DoD**:
- ✅ Agent 能启动并接收请求
- ✅ Agent 能调用 5 个 MCP 工具
- ✅ 会话历史保存到 Agent DB
- ✅ 证据写入 Business DB
- ✅ 动作知识库自动更新

---

### **阶段 4: Go 后端数据库接入**（4小时）

**时间**: 与阶段 3 并行或之后
**位置**: `221b-go/internal/data/`

#### 4.1 实现 PostgreSQL Repo（2小时）

创建 `internal/data/postgres/case.go`:

```go
package postgres

import (
    "context"
    "database/sql"
    
    "github.com/221b/221b-go/internal/biz"
)

type caseRepo struct {
    db *sql.DB
}

func NewCaseRepo(db *sql.DB) biz.CaseRepo {
    return &caseRepo{db: db}
}

func (r *caseRepo) Save(ctx context.Context, c *biz.Case) error {
    _, err := r.db.ExecContext(ctx, `
        INSERT INTO cases (case_id, tenant_id, state, priority, created_at, updated_at)
        VALUES ($1, $2, $3, $4, NOW(), NOW())
        ON CONFLICT (case_id) DO UPDATE SET
            state = EXCLUDED.state,
            priority = EXCLUDED.priority,
            updated_at = NOW()
    `, c.CaseID, c.TenantID, c.State, c.Priority)
    
    return err
}

func (r *caseRepo) Get(ctx context.Context, tenant, id string) (*biz.Case, error) {
    var c biz.Case
    err := r.db.QueryRowContext(ctx, `
        SELECT case_id, tenant_id, state, priority, created_at
        FROM cases
        WHERE tenant_id = $1 AND case_id = $2 AND deleted_at IS NULL
    `, tenant, id).Scan(&c.CaseID, &c.TenantID, &c.State, &c.Priority, &c.CreatedAt)
    
    if err == sql.ErrNoRows {
        return nil, errors.NotFound("CASE_NOT_FOUND", "case not found")
    }
    return &c, err
}
```

#### 4.2 实现 Neo4j Repo（1小时）

创建 `internal/data/neo4j/graph.go`:

```go
package neo4j

import (
    "context"
    
    "github.com/neo4j/neo4j-go-driver/v5/neo4j"
    "github.com/221b/221b-go/internal/biz"
)

type graphRepo struct {
    driver neo4j.DriverWithContext
}

func NewGraphRepo(driver neo4j.DriverWithContext) biz.GraphRepo {
    return &graphRepo{driver: driver}
}

func (r *graphRepo) TraceFunds(ctx context.Context, req *biz.TraceFundsRequest) (*biz.FundsPath, error) {
    session := r.driver.NewSession(ctx, neo4j.SessionConfig{})
    defer session.Close(ctx)
    
    result, err := session.Run(ctx, `
        MATCH path = (from:Account {id: $from_id})-[txns:TRANSACTED*1..5]->(to:Account {id: $to_id})
        WHERE ALL(i IN range(0, size(txns)-2) WHERE txns[i].occurred_at < txns[i+1].occurred_at)
          AND ALL(txn IN txns WHERE txn.amount >= $min_amount)
          AND from.case_id = $case_id
        RETURN path
        LIMIT 10
    `, map[string]any{
        "from_id": req.FromAccount,
        "to_id": req.ToAccount,
        "case_id": req.CaseID,
        "min_amount": req.MinAmountMinor,
    })
    
    // 解析结果...
    return paths, err
}
```

#### 4.3 切换 Wire 依赖注入（30分钟）

修改 `cmd/b221/wire.go`:

```go
//go:build wireinject

package main

import (
    "github.com/google/wire"
    "github.com/221b/221b-go/internal/data/postgres"  // 新增
    "github.com/221b/221b-go/internal/data/neo4j"     // 新增
    // "github.com/221b/221b-go/internal/data/memory" // 注释掉
)

func initApp(*conf.Server, *conf.Data, log.Logger) (*kratos.App, error) {
    panic(wire.Build(
        server.ProviderSet,
        data.ProviderSet,
        biz.ProviderSet,
        service.ProviderSet,
        
        // 数据库版本
        postgres.NewCaseRepo,
        postgres.NewEvidenceRepo,
        neo4j.NewGraphRepo,
        
        // 内存版本（注释掉）
        // memory.NewCaseRepo,
        // memory.NewGraphRepo,
        
        newApp,
    ))
}
```

#### 4.4 验证数据库切换（30分钟）

```bash
# 重新生成 Wire
cd 221b-go
make generate

# 重启 Go 服务
go run ./cmd/b221 -conf ./configs

# 测试 MCP 工具（应该从 PostgreSQL 读取）
curl -X POST http://localhost:8100/mcp \
  -H "Content-Type: application/json" \
  -d '{
    "tool": "get_case_brief",
    "args": {"case_id": "case-demo-002"}
  }'
```

**验证点**:
```sql
-- 查看 Go 是否从 PostgreSQL 读取
docker exec b221-postgres psql -U b221 -d 221b -c \
  "SELECT pg_stat_activity.query FROM pg_stat_activity WHERE application_name LIKE '%b221%';"
```

**DoD**:
- ✅ `internal/data/postgres/` 实现完成
- ✅ `internal/data/neo4j/` 实现完成
- ✅ Wire 切换到数据库版本
- ✅ MCP 工具从 PostgreSQL/Neo4j 读写数据
- ✅ Agent 无感知（接口未变）

---

### **阶段 5: 全链路集成测试**（2小时）

**时间**: 阶段 3 + 4 完成后

#### 5.1 启动完整系统

```bash
# 一键启动脚本
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore

# 启动所有服务
make start-all
# 或手动:
# 1. docker-compose up -d (Business DB)
# 2. cd 221b-ai-agent/deploy && docker-compose -f docker-compose-agent.yaml up -d (Agent DB)
# 3. cd ../../221b-go && go run ./cmd/b221 (Go Backend)
# 4. cd ../221b-ai-agent && uvicorn server:app --port 7000 (Agent)
```

#### 5.2 端到端测试场景

**场景: 调查 case-demo-002 跨境洗钱案件**

```bash
# 1. Agent 启动调查
curl -X POST http://localhost:7000/investigate \
  -H "Content-Type: application/json" \
  -d '{
    "case_id": "case-demo-002",
    "analyst_uid": "alice",
    "question": "分析 HK004 到 TH001 的资金路径，检查是否涉及分层洗钱"
  }'

# 2. 查看 Agent 执行轨迹（Agent DB）
docker exec 221b-agent-postgres psql -U agent -d 221b_agent -c \
  "SELECT 
     checkpoint_id,
     jsonb_array_length(checkpoint->'channel_values'->'messages') as message_count,
     created_at
   FROM checkpoints 
   WHERE thread_id='case-demo-002' 
   ORDER BY created_at DESC 
   LIMIT 5;"

# 3. 查看 Agent 发现的证据（Business DB）
docker exec b221-postgres psql -U b221 -d 221b -c \
  "SELECT evidence_id, kind, title, status, created_at 
   FROM evidence 
   WHERE case_id='case-demo-002' 
   ORDER BY created_at DESC 
   LIMIT 10;"

# 4. 查看 Agent 生成的调查报告
docker exec b221-postgres psql -U b221 -d 221b -c \
  "SELECT case_id, state, risk_suggestion, report_draft 
   FROM cases 
   WHERE case_id='case-demo-002';"
```

#### 5.3 验证数据流向

**期望结果**:

1. **Agent DB (221b_agent)**:
   - ✅ `checkpoints` 表有 case-demo-002 的会话记录
   - ✅ `investigation_memory` 有 Agent 的推理记录
   - ✅ `action_knowledge` 统计更新

2. **Business DB (221b)**:
   - ✅ `cases` 表的 case-demo-002 状态更新为 `investigating`
   - ✅ `evidence` 表新增 Agent 发现的证据
   - ✅ `audit_events` 记录 Agent 的工具调用

3. **数据隔离**:
   - ✅ Agent DB 不包含业务数据（cases, transactions）
   - ✅ Business DB 不包含会话数据（checkpoints）
   - ✅ 两个数据库通过 API 协作，无直接连接

**DoD**:
- ✅ 全链路测试通过
- ✅ Agent 能完整执行调查流程
- ✅ 双数据库数据流向正确
- ✅ 数据隔离验证通过

---

## 📋 DoD 总清单

### 基础设施
- [ ] Business Database 运行 (`:5432`)
- [ ] Agent Database 运行 (`:5433`)
- [ ] Neo4j 运行 (`:7474/:7687`)
- [ ] Redis 运行 (`:6379`)
- [ ] Redpanda 运行 (`:9092`)

### Go 后端
- [ ] `internal/data/postgres/` 实现完成
- [ ] `internal/data/neo4j/` 实现完成
- [ ] Wire 切换到数据库版本
- [ ] 所有 M0-M5 测试通过

### AI Agent
- [ ] Agent DB Schema 创建
- [ ] LangGraph + Checkpointer 实现
- [ ] MCP Client 封装完成
- [ ] 双数据库访问正常

### 集成测试
- [ ] Agent 能调用 5 个 MCP 工具
- [ ] 会话持久化到 Agent DB
- [ ] 证据写入 Business DB
- [ ] 全链路端到端测试通过

---

## 🎯 成功标准

**Demo 时能展示**:

1. ✅ **双数据库架构**:
   - Business DB (`:5432`): 展示案件、交易、图谱
   - Agent DB (`:5433`): 展示会话历史、SOP、知识库

2. ✅ **AI Agent 调查**:
   - 输入案件 ID
   - Agent 自动查询数据、分析、生成报告
   - 实时显示推理过程

3. ✅ **数据流向**:
   - Agent 通过 MCP 读取 Business DB
   - Agent 写入证据到 Business DB
   - Agent 会话存储在 Agent DB

4. ✅ **架构讲解**:
   - 为什么需要双数据库
   - 如何保证数据一致性
   - 如何实现数据隔离

---

## ⚡ 快速命令参考

```bash
# === 启动所有服务 ===
cd 221b-explore
make start-all

# === 查看服务状态 ===
docker ps | grep 221b

# === 查看数据库 ===
# Business DB
docker exec b221-postgres psql -U b221 -d 221b -c "SELECT case_id, state FROM cases;"

# Agent DB
docker exec 221b-agent-postgres psql -U agent -d 221b_agent -c "SELECT thread_id, COUNT(*) FROM checkpoints GROUP BY thread_id;"

# Neo4j
open http://localhost:7474

# === 测试 Agent ===
curl -X POST http://localhost:7000/investigate \
  -H "Content-Type: application/json" \
  -d '{"case_id": "case-demo-002", "analyst_uid": "alice"}'

# === 停止所有服务 ===
make stop-all
docker-compose down
cd 221b-ai-agent/deploy && docker-compose -f docker-compose-agent.yaml down
```

---

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
