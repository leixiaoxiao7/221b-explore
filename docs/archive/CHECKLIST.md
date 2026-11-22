# 221b 项目检查清单

> 使用此清单跟踪你的进度

---

## ✅ 文档完成情况

- [x] **快速参考_QUICKREF.md** - 你最需要的文档
- [x] **实施时间线_TIMELINE.md** - 5 个阶段完整实施
- [x] **24小时开发方案.md** - 已更新双数据库内容
- [x] **数据库方案.md** - 双数据库架构设计
- [x] **数据库实施指南_for_Grok.md** - AI 执行版
- [x] **更新总结_SUMMARY.md** - 本次更新说明
- [x] **Makefile** - 一键命令
- [x] **scripts/seed-full-data.sh** - 种子数据脚本
- [x] **README.md** - 已更新导航

---

## 📋 实施进度

### 阶段 1: Business Database（30分钟）

- [ ] 启动 Business DB 集群
  ```bash
  cd deploy && docker-compose up -d
  ```
- [ ] 验证容器健康
  ```bash
  docker-compose ps
  ```
- [ ] 注入种子数据
  ```bash
  ./scripts/seed-full-data.sh
  ```
- [ ] 验证数据
  ```bash
  docker exec b221-postgres psql -U b221 -d 221b -c "SELECT COUNT(*) FROM cases;"
  open http://localhost:7474
  ```

**检查点**:
- [ ] b221-postgres 运行在 :5432
- [ ] b221-neo4j 运行在 :7474/:7687
- [ ] b221-redis 运行在 :6379
- [ ] b221-redpanda 运行在 :9092
- [ ] PostgreSQL 有 3 个案件
- [ ] Neo4j 有图谱数据

---

### 阶段 2: Agent Database（30分钟）

- [ ] 创建 Agent DB 目录
  ```bash
  cd 221b-ai-agent && mkdir -p deploy/db
  ```
- [ ] 创建 agent-schema.sql
  - [ ] checkpoints 表
  - [ ] conversations 表
  - [ ] sop_templates 表
  - [ ] action_knowledge 表
  - [ ] user_profiles 表
  - [ ] investigation_memory 表
- [ ] 创建 docker-compose-agent.yaml
  - [ ] PostgreSQL :5433
  - [ ] 挂载 agent-schema.sql
- [ ] 启动 Agent DB
  ```bash
  cd deploy && docker-compose -f docker-compose-agent.yaml up -d
  ```
- [ ] 验证
  ```bash
  docker exec 221b-agent-postgres psql -U agent -d 221b_agent -c "\dt"
  ```

**检查点**:
- [ ] 221b-agent-postgres 运行在 :5433
- [ ] Agent DB 有 6 张表
- [ ] 与 Business DB 隔离

---

### 阶段 3: Agent 开发（3-4小时）

#### 3.1 环境设置
- [ ] 创建虚拟环境
  ```bash
  python3 -m venv venv && source venv/bin/activate
  ```
- [ ] 安装依赖
  ```bash
  pip install langgraph langchain-anthropic httpx asyncpg pydantic pydantic-settings uvicorn fastapi
  ```

#### 3.2 核心文件
- [ ] config.py - 双数据库配置
- [ ] database.py - Agent DB 访问层
- [ ] mcp_client.py - MCP 工具封装
- [ ] agent.py - LangGraph + Checkpointer
- [ ] server.py - FastAPI 服务器
- [ ] .env - 环境变量（ANTHROPIC_API_KEY）

#### 3.3 实现功能
- [ ] AgentDatabase 类（6 个方法）
- [ ] LangGraph workflow（plan + execute）
- [ ] PostgresSaver Checkpointer
- [ ] MCP 工具调用（5 个工具）
- [ ] FastAPI /investigate 端点

#### 3.4 测试
- [ ] Agent 能启动
  ```bash
  uvicorn server:app --port 7000
  ```
- [ ] Agent 能连接 Agent DB
- [ ] Agent 能调用 MCP Tools
- [ ] 触发调查测试
  ```bash
  curl -X POST http://localhost:7000/investigate -d '{"case_id":"case-demo-002","analyst_uid":"alice"}'
  ```

**检查点**:
- [ ] Agent 服务运行在 :7000
- [ ] 会话保存到 Agent DB
- [ ] 证据写入 Business DB
- [ ] 双数据库数据流验证通过

---

### 阶段 4: Go 数据库接入（2-3小时）

#### 4.1 PostgreSQL Repo
- [ ] internal/data/postgres/case.go
- [ ] internal/data/postgres/evidence.go
- [ ] internal/data/postgres/audit.go

#### 4.2 Neo4j Repo
- [ ] internal/data/neo4j/graph.go

#### 4.3 Wire 切换
- [ ] 修改 cmd/b221/wire.go
  - [ ] 从 memory.NewCaseRepo
  - [ ] 到 postgres.NewCaseRepo
- [ ] 重新生成
  ```bash
  make generate
  ```

#### 4.4 配置
- [ ] configs/config.yaml
  - [ ] 添加 PostgreSQL 连接
  - [ ] 添加 Neo4j 连接

#### 4.5 测试
- [ ] Go 能连接 PostgreSQL
- [ ] Go 能连接 Neo4j
- [ ] MCP Tools 从数据库读写
- [ ] Agent 无感知（接口未变）

**检查点**:
- [ ] Go 不再使用内存存储
- [ ] MCP Tools 返回数据库数据
- [ ] Agent 能正常工作

---

### 阶段 5: 全链路测试（1小时）

#### 5.1 启动所有服务
- [ ] Business DB（4 个容器）
- [ ] Agent DB（1 个容器）
- [ ] Go Backend
  ```bash
  cd 221b-go && go run ./cmd/b221 -conf ./configs
  ```
- [ ] Agent
  ```bash
  cd 221b-ai-agent && uvicorn server:app --port 7000
  ```

#### 5.2 端到端测试
- [ ] 触发调查
- [ ] 查看 Agent DB checkpoints
- [ ] 查看 Business DB evidence
- [ ] 验证数据流向

#### 5.3 Demo 准备
- [ ] 录制演示视频（2分钟）
- [ ] 准备架构图
- [ ] 准备讲解口径

**检查点**:
- [ ] 全链路测试通过
- [ ] 双数据库数据流正确
- [ ] Demo 脚本就绪

---

## 🎯 最终验收

### 基础设施
- [ ] 5 个数据库容器全部 healthy
- [ ] Business DB 有完整数据
- [ ] Agent DB 有完整 Schema

### 功能验证
- [ ] Agent 能调用 5 个 MCP 工具
- [ ] Agent 会话持久化到 Agent DB
- [ ] Agent 证据写入 Business DB
- [ ] Go 从数据库读写数据

### Demo 准备
- [ ] 能从零启动（3分钟内）
- [ ] 能展示双数据库架构
- [ ] 能演示完整调查流程
- [ ] 能讲解设计决策

---

## 📊 时间预估

| 阶段 | 任务 | 预计时间 | 实际时间 |
|-----|------|---------|---------|
| 1 | Business DB | 30 min | ___ |
| 2 | Agent DB | 30 min | ___ |
| 3 | Agent 开发 | 3-4 h | ___ |
| 4 | Go 数据库接入 | 2-3 h | ___ |
| 5 | 全链路测试 | 1 h | ___ |
| **总计** | | **7-9 h** | ___ |

---

## 🆘 遇到问题？

### 问题追踪

| 问题 | 解决方案 | 状态 |
|-----|---------|-----|
|  |  |  |

### 常见问题参考

- 端口冲突 → `快速参考_QUICKREF.md` 🆘 遇到问题？章节
- 容器未启动 → `make status` 查看状态
- Agent 连接失败 → 检查 Agent DB 容器和配置
- Go 连接失败 → 检查 configs/config.yaml

---

## 📞 获取帮助

1. **阅读文档**:
   - 快速参考: `快速参考_QUICKREF.md`
   - 详细步骤: `实施时间线_TIMELINE.md`

2. **运行诊断**:
   ```bash
   make status
   make verify
   make info
   ```

3. **查看日志**:
   ```bash
   docker logs b221-postgres
   docker logs 221b-agent-postgres
   docker logs b221-neo4j
   ```

---

## ✅ 完成标志

当所有检查点都打勾后，你就可以：

1. **展示 Demo**
   - 双数据库架构
   - Agent 实时调查
   - 数据流向验证

2. **讲解设计**
   - 为什么需要两个数据库
   - 如何保证数据一致性
   - 如何实现数据隔离

3. **回答问题**
   - 架构决策
   - 技术选型
   - 扩展性

**恭喜！项目就绪 🎉**

---

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
