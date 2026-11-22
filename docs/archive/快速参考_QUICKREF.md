# 221b 快速参考 - 我该做什么？

> **一句话总结**：先搭两个数据库，再开发 Agent，最后接通数据库

---

## 🎯 当前状态检查

```bash
# 在 221b-explore 目录执行
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore

# 检查 Go 后端状态
cd 221b-go && git log --oneline -1
# 期望: M0-M5 已完成

# 检查数据库状态
docker ps | grep 221b
# 期望: 看到 4-5 个容器（如果已启动）
```

---

## 📋 执行清单（按顺序）

### ✅ 第 1 步：启动 Business Database（30 分钟）

**目的**: 启动 Go 后端的数据库集群

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore

# 1. 启动数据库
cd deploy
docker-compose up -d

# 2. 等待启动
sleep 30
docker-compose ps  # 应该看到 4 个 healthy

# 3. 注入种子数据
cd ..
./scripts/seed-full-data.sh

# 4. 验证
docker exec b221-postgres psql -U b221 -d 221b -c "SELECT COUNT(*) FROM cases;"
# 期望: 3

open http://localhost:7474  # Neo4j Browser
# 登录: neo4j / dev-password
```

**检查点**:
- [ ] b221-postgres 容器运行在 `:5432`
- [ ] b221-neo4j 容器运行在 `:7474/:7687`
- [ ] b221-redis 容器运行在 `:6379`
- [ ] b221-redpanda 容器运行在 `:9092`
- [ ] PostgreSQL 有 3 个演示案件
- [ ] Neo4j 有图谱数据

**如果失败**: 查看 [`实施时间线_TIMELINE.md` 阶段 1](#)

---

### ✅ 第 2 步：搭建 Agent Database（30 分钟）

**目的**: 为 Python Agent 创建专属数据库

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-ai-agent

# 1. 创建目录
mkdir -p deploy/db

# 2. 创建 Agent Schema
# 复制模板或手动创建 deploy/db/agent-schema.sql
# 包含: checkpoints, conversations, sop_templates, action_knowledge, user_profiles, investigation_memory
```

**agent-schema.sql 快速模板**:
```sql
-- checkpoints (LangGraph 会话)
CREATE TABLE checkpoints (
    thread_id TEXT NOT NULL,
    checkpoint_id TEXT NOT NULL,
    checkpoint JSONB NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    PRIMARY KEY (thread_id, checkpoint_id)
);

-- conversations (对话历史)
CREATE TABLE conversations (
    conversation_id TEXT PRIMARY KEY,
    case_id TEXT NOT NULL,
    role TEXT NOT NULL,
    content TEXT NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- sop_templates (SOP 模板)
CREATE TABLE sop_templates (
    sop_id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    category TEXT NOT NULL,
    investigation_steps JSONB,
    is_active BOOLEAN DEFAULT TRUE
);

-- action_knowledge (动作知识库)
CREATE TABLE action_knowledge (
    action_id TEXT PRIMARY KEY,
    problem_type TEXT NOT NULL,
    tool_name TEXT NOT NULL,
    usage_count INTEGER DEFAULT 0,
    success_count INTEGER DEFAULT 0
);

-- user_profiles (用户画像)
CREATE TABLE user_profiles (
    user_id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL,
    preferred_language TEXT DEFAULT 'zh'
);

-- investigation_memory (调查记忆)
CREATE TABLE investigation_memory (
    memory_id TEXT PRIMARY KEY,
    case_id TEXT NOT NULL,
    memory_type TEXT NOT NULL,
    content TEXT NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW()
);
```

**docker-compose-agent.yaml**:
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
      - "5433:5432"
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

```bash
# 3. 启动 Agent Database
cd deploy
docker-compose -f docker-compose-agent.yaml up -d

# 4. 验证
docker exec 221b-agent-postgres psql -U agent -d 221b_agent -c "\dt"
# 期望: 看到 6 张表
```

**检查点**:
- [ ] 221b-agent-postgres 容器运行在 `:5433`
- [ ] Agent DB 有 6 张表
- [ ] 与 Business DB (`:5432`) 隔离

**如果失败**: 查看 [`实施时间线_TIMELINE.md` 阶段 2](#)

---

### ✅ 第 3 步：开发 Agent 核心（3-4 小时）

**目的**: 实现 LangGraph + 双数据库访问

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-ai-agent

# 1. 设置环境
python3 -m venv venv
source venv/bin/activate

# 2. 安装依赖
pip install langgraph langchain-anthropic httpx asyncpg pydantic pydantic-settings uvicorn fastapi

# 3. 创建核心文件
touch config.py agent.py mcp_client.py database.py server.py
```

**config.py** (关键配置):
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
    
    class Config:
        env_file = ".env"

settings = Settings()
```

**agent.py** (核心逻辑):
```python
from langgraph.checkpoint.postgres import PostgresSaver
from langchain_anthropic import ChatAnthropic

from config import settings
from database import AgentDatabase

# Agent DB
agent_db = AgentDatabase(settings.agent_db_url)

# Checkpointer (Agent DB)
checkpointer = PostgresSaver(settings.agent_db_url)

# LLM + MCP Tools
llm = ChatAnthropic(api_key=settings.anthropic_api_key, model="claude-sonnet-4-20250514")
# ... (完整实现见 实施时间线_TIMELINE.md 阶段 3)
```

**检查点**:
- [ ] Agent 能启动 (`uvicorn server:app --port 7000`)
- [ ] Agent 能连接 Agent DB
- [ ] Agent 能通过 MCP 调用 Go 后端

**如果失败**: 查看 [`实施时间线_TIMELINE.md` 阶段 3](#)

---

### ✅ 第 4 步：Go 后端接入数据库（2-3 小时）

**目的**: Go 从内存切换到 PostgreSQL/Neo4j

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-go

# 1. 创建 data/postgres 实现
mkdir -p internal/data/postgres
touch internal/data/postgres/case.go
touch internal/data/postgres/evidence.go

# 2. 创建 data/neo4j 实现
mkdir -p internal/data/neo4j
touch internal/data/neo4j/graph.go

# 3. 修改 Wire (cmd/b221/wire.go)
# 从: memory.NewCaseRepo
# 到: postgres.NewCaseRepo

# 4. 重新生成
make generate

# 5. 重启 Go
go run ./cmd/b221 -conf ./configs
```

**检查点**:
- [ ] Go 能连接 PostgreSQL (`:5432`)
- [ ] Go 能连接 Neo4j (`:7687`)
- [ ] MCP Tools 从数据库读写数据（不再是内存）

**如果失败**: 查看 [`实施时间线_TIMELINE.md` 阶段 4](#)

---

### ✅ 第 5 步：全链路测试（1 小时）

**目的**: 验证双数据库 + Agent + Go 完整流程

```bash
# Terminal 1: Go 后端
cd 221b-go
go run ./cmd/b221 -conf ./configs

# Terminal 2: Agent
cd 221b-ai-agent
source venv/bin/activate
uvicorn server:app --port 7000

# Terminal 3: 测试
curl -X POST http://localhost:7000/investigate \
  -H "Content-Type: application/json" \
  -d '{
    "case_id": "case-demo-002",
    "analyst_uid": "alice"
  }'
```

**验证数据流**:
```bash
# 1. Agent DB: 查看会话
docker exec 221b-agent-postgres psql -U agent -d 221b_agent -c \
  "SELECT thread_id, COUNT(*) FROM checkpoints GROUP BY thread_id;"

# 2. Business DB: 查看 Agent 写入的证据
docker exec b221-postgres psql -U b221 -d 221b -c \
  "SELECT evidence_id, title FROM evidence WHERE case_id='case-demo-002' ORDER BY created_at DESC LIMIT 5;"
```

**检查点**:
- [ ] Agent 能完整执行调查
- [ ] Agent 会话保存到 Agent DB (`:5433`)
- [ ] Agent 发现的证据写入 Business DB (`:5432`)
- [ ] 双数据库数据流向正确

**如果失败**: 查看 [`实施时间线_TIMELINE.md` 阶段 5](#)

---

## 🆘 遇到问题？

### 端口冲突
```bash
# 查看占用
lsof -i :5432
lsof -i :5433

# 停止本地 PostgreSQL
brew services stop postgresql
```

### 容器未启动
```bash
# 查看日志
docker logs b221-postgres
docker logs 221b-agent-postgres

# 重新创建
docker-compose down -v
docker-compose up -d
```

### Agent 连接失败
```bash
# 检查 Agent DB 连接
docker exec 221b-agent-postgres psql -U agent -d 221b_agent -c "SELECT 1;"

# 检查 Python 依赖
pip list | grep asyncpg
```

### Go 连接失败
```bash
# 检查配置
cat 221b-go/configs/config.yaml | grep -A5 data:

# 测试连接
docker exec b221-postgres psql -U b221 -d 221b -c "SELECT COUNT(*) FROM cases;"
```

---

## 📚 详细文档

- **完整时间线**: [`实施时间线_TIMELINE.md`](实施时间线_TIMELINE.md)
- **双数据库设计**: [`数据库方案.md`](数据库方案.md)
- **Grok 执行指南**: [`数据库实施指南_for_Grok.md`](数据库实施指南_for_Grok.md)
- **24小时方案**: [`24小时开发方案.md`](24小时开发方案.md)

---

## ✅ 成功标准

**你应该能够**:
1. 启动 2 个 PostgreSQL (`:5432` 和 `:5433`)
2. Agent 能调用 5 个 MCP 工具
3. Agent 会话存储在 Agent DB
4. Agent 证据写入 Business DB
5. 全链路端到端测试通过

**Demo 时展示**:
1. 双数据库架构图
2. Agent 实时调查过程
3. 数据流向验证（两个数据库的数据变化）

---

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
