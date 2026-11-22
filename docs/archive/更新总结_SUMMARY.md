# 221b 项目更新总结

> 时间: 2026-11-21
> 更新: 双数据库架构设计与实施方案完成

---

## 📝 本次更新内容

### 1. 架构决策：双数据库设计

**核心变更**: 从单数据库架构升级为**双数据库架构**

#### 架构对比

**旧方案（单数据库）**:
```
Agent → MCP Tools → Go Backend → PostgreSQL (单一数据库)
         ↓ Checkpointer
         PostgreSQL (同一个数据库)
```

**新方案（双数据库）**:
```
Agent → MCP Tools → Go Backend → Business DB (PG :5432)
  ↓ Checkpointer
  Agent DB (PG :5433)
```

#### 为什么需要两个数据库？

| 关注点 | Business DB | Agent DB |
|--------|-------------|----------|
| 数据内容 | 案件、交易、证据、审计 | 会话、SOP、知识、记忆 |
| 写入方 | Go 后端 | Python Agent |
| 生命周期 | 长期存储（合规） | 可定期清理 |
| Schema 演进 | 严格审计 | 快速迭代 |

---

### 2. 新增文档

#### ⭐ 核心文档

1. **[快速参考_QUICKREF.md](快速参考_QUICKREF.md)**
   - **你最需要的文档**
   - 清晰的执行清单（第 1-5 步）
   - 每步的检查点和失败处理
   - 快速命令参考

2. **[实施时间线_TIMELINE.md](实施时间线_TIMELINE.md)**
   - 完整的 5 个阶段
   - 每个阶段的详细实现
   - 双数据库代码示例
   - DoD（完成标准）

#### 📚 更新文档

3. **[24小时开发方案.md](24小时开发方案.md)** - 已更新
   - 新增：Agent Database 搭建步骤
   - 新增：双数据库配置说明
   - 更新：Agent 开发流程（3.2.0 - 3.2.3）

4. **[数据库方案.md](数据库方案.md)** - 已更新
   - 新增：双数据库设计原理章节
   - 新增：Agent Database Schema（6 张表）
   - 新增：数据流向图（Mermaid）

5. **[数据库实施指南_for_Grok.md](数据库实施指南_for_Grok.md)** - 已更新
   - 阶段 1：Business Database 搭建
   - 阶段 2：Agent Database 搭建（新增）

#### 🛠️ 工具文件

6. **[Makefile](Makefile)** - 新增
   - `make start-all` - 一键启动双数据库
   - `make seed-data` - 注入种子数据
   - `make verify` - 验证双数据库
   - `make test-agent` - 测试 Agent
   - `make dev` - 开发模式

7. **[scripts/seed-full-data.sh](scripts/seed-full-data.sh)** - 已存在
   - Business DB 全量种子数据
   - 3 个演示案件、11 个主体、11 笔交易
   - Neo4j 图谱数据

---

## 🎯 关键设计点

### 数据隔离

**Agent DB (`:5433`)** 存储:
- `checkpoints` - LangGraph 会话（thread_id = case_id）
- `conversations` - 对话历史
- `sop_templates` - 动态 SOP 模板
- `action_knowledge` - Agent 学习的动作效果
- `user_profiles` - 用户画像
- `investigation_memory` - 调查短期记忆

**Business DB (`:5432`)** 存储:
- `cases` - 案件
- `transactions` - 交易
- `subjects` - 主体
- `evidence` - 证据
- `audit_events` - 审计
- `reviews` - 审核
- `alert_dedup` - 去重
- `investigation_actions` - 动作记录

### 数据协作

1. **Agent 读取 Business DB**:
   - 通过 MCP Tools API（间接）
   - 例: `get_case_brief(case_id)` → Go 查询 PostgreSQL

2. **Agent 写入 Business DB**:
   - 通过 MCP Tools API（间接）
   - 例: `radix_search()` → Go 写入 `evidence` 表

3. **Agent 读写 Agent DB**:
   - 直连（Checkpointer + AgentDatabase 类）
   - 例: LangGraph 自动保存会话到 `checkpoints`

4. **软关联**:
   - 通过 `case_id` / `thread_id` 关联
   - 无跨库外键

---

## 📋 执行路径（清晰版）

### 现在立即做

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore

# 1. 启动双数据库
make start-all

# 2. 注入种子数据
make seed-data

# 3. 验证
make verify
make status
```

### 接下来做（Agent 开发）

**步骤 1**: 创建 Agent Database Schema
```bash
cd 221b-ai-agent
mkdir -p deploy/db
# 复制 agent-schema.sql（见快速参考_QUICKREF.md）
# 复制 docker-compose-agent.yaml
```

**步骤 2**: 启动 Agent Database
```bash
cd deploy
docker-compose -f docker-compose-agent.yaml up -d
```

**步骤 3**: 开发 Agent 核心
```bash
# 安装依赖
pip install langgraph langchain-anthropic asyncpg pydantic uvicorn fastapi

# 创建核心文件
# - config.py (双数据库配置)
# - agent.py (LangGraph + Checkpointer)
# - database.py (Agent DB 访问层)
# - mcp_client.py (MCP 工具封装)
# - server.py (FastAPI)
```

**步骤 4**: Go 后端数据库接入
```bash
cd 221b-go

# 实现 data/postgres
# 实现 data/neo4j
# 修改 Wire 依赖注入
make generate
```

**步骤 5**: 全链路测试
```bash
make test-agent
```

---

## ✅ 验收标准

### 基础设施
- [ ] Business DB 运行在 `:5432`（4 个容器）
- [ ] Agent DB 运行在 `:5433`（1 个容器）
- [ ] 所有容器 healthy

### 数据验证
- [ ] Business DB 有 3 个演示案件
- [ ] Business DB 有完整图谱数据
- [ ] Agent DB 有 6 张表

### Agent 功能
- [ ] Agent 能调用 5 个 MCP 工具
- [ ] Agent 会话保存到 Agent DB
- [ ] Agent 发现的证据写入 Business DB

### 数据流
- [ ] Agent → MCP → Go → Business DB（读写）
- [ ] Agent → Agent DB（直连）
- [ ] 双数据库数据隔离验证通过

---

## 📚 文档索引

### 从哪里开始？

**第一次执行**: [`快速参考_QUICKREF.md`](快速参考_QUICKREF.md)

**需要详细步骤**: [`实施时间线_TIMELINE.md`](实施时间线_TIMELINE.md)

**面试前冲刺**: [`24小时开发方案.md`](24小时开发方案.md)

**理解架构设计**: [`数据库方案.md`](数据库方案.md)

**给 AI 执行**: [`数据库实施指南_for_Grok.md`](数据库实施指南_for_Grok.md)

### 文档关系图

```
快速参考 (QUICKREF) ← 从这里开始
    ↓
实施时间线 (TIMELINE) ← 完整步骤
    ↓
24小时方案 ← 压缩版
    ↓
数据库方案 ← 设计原理
    ↓
实施指南 (Grok) ← AI 执行版
```

---

## 🎯 下周一面试准备

### Demo 脚本

1. **展示双数据库架构**（2 分钟）
   - 打开两个 psql 终端
   - Business DB: `\dt` 显示 8 张表
   - Agent DB: `\dt` 显示 6 张表

2. **启动 Agent 调查**（3 分钟）
   ```bash
   curl -X POST http://localhost:7000/investigate \
     -d '{"case_id": "case-demo-002", "analyst_uid": "alice"}'
   ```

3. **验证数据流向**（2 分钟）
   - Agent DB: 查询 `checkpoints` 表（会话历史）
   - Business DB: 查询 `evidence` 表（Agent 写入的证据）
   - Neo4j Browser: 显示图谱

4. **讲解架构决策**（3 分钟）
   - 为什么需要两个数据库
   - 如何保证数据一致性
   - 如何实现数据隔离

### 口径准备

**问**: "为什么不用一个数据库？"

**答**: "业务数据和 Agent 数据有不同的生命周期和演进速度。Business DB 需要严格审计、长期存储，Schema 变更慎重。Agent DB 是 AI 实验场，需要快速迭代、存储会话和知识库，可以定期清理。物理隔离让两者独立扩展，通过 API 协作保证松耦合。"

**问**: "如何保证一致性？"

**答**: "通过 `case_id` 软关联，无跨库外键。Agent 通过 MCP Tools 间接访问 Business DB，所有写入经过 Go 后端的事务保证。Checkpointer 和业务数据在不同事务边界，采用最终一致性。这是典型的微服务架构模式。"

---

## 🚀 立即行动

```bash
# 1. 查看当前状态
cd 221b-explore
make status

# 2. 如果未启动，启动所有服务
make dev

# 3. 查看数据库连接信息
make info

# 4. 阅读快速参考
cat 快速参考_QUICKREF.md

# 5. 开始 Agent 开发
cd 221b-ai-agent
# 按照 实施时间线_TIMELINE.md 阶段 2-3 执行
```

---

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
