# 221b-explore - AML Investigation Platform

> 🚀 **只有几小时开发时间？** 直接打开 **[START_HERE.md](START_HERE.md)** ⭐

香港 RegTech 公司 221b 的 AI 驱动反洗钱调查平台 Demo。

---

## ⚡ 快速开始（5分钟）

```bash
# 1. 启动所有数据库
make dev

# 2. 启动后端
cd 221b-go
export B221_DEV_JWT_SECRET=dev B221_DEV_LOGIN=1
go run ./cmd/b221 -conf ./configs

# 3. 启动 agent-sim（另一终端）
cd 221b-go
go run ./cmd/agent-sim

# 4. 启动前端（另一终端）
cd 221b-web
npm install && npm run dev
# 打开 http://127.0.0.1:5173
```

**验证**: 登录 Alice → Ingest 用户灌告警 → 回到 Alice 开始调查 → 看到事件流 ✅

---

## 📁 项目结构

```
221b-explore/           # 本目录（配置、脚本、文档）
├── 221b-go/           # Go 后端 (M0-M5 完成)
├── 221b-web/          # Vue 3 前端 (完整实现)
├── 221b-ai-agent/     # Python Agent (待开发)
├── docker-compose.yml # 数据库集群
└── docs/              # 文档
```

---

## 📊 当前状态

### ✅ 已完成（可直接使用）
- **221b-go**: M0-M5 完成，内存存储，所有 API 就绪
- **221b-web**: P0/P1/P2 完整实现，SSE 实时事件
- **agent-sim**: Go 模拟器，完整调查流程
- **数据库集群**: PostgreSQL, Neo4j, Redis, Redpanda 已运行
- **Agent Database**: Schema 已创建，表结构就绪

### 🔄 进行中（你的任务）
- Go 后端连接真实数据库（从内存切换）
- Python Agent 开发（LangGraph + MCP）
- 全链路集成测试

---


## 🏗️ 核心架构

### 系统全景图


```
┌──────────────────────────────────────────┐   ┌──────────────────────────────────────────┐
│ 业务库：银行的账本                          │   │ Agent 库：机器人自己的笔记本               │
│ 容器可以开着。Go 现在不连，案子在内存里。     │   │ 容器和 6 张表已经有了。Python 还没写入。    │
├────────────┬──────────┬────────┬─────────┤   ├──────────────────────────────────────────┤
│ PostgreSQL │  Neo4j   │ Redis  │Redpanda │   │ PostgreSQL :5433   库名 221b_agent       │
│   :5432    │  :7687   │ :6379  │ :9092   │   │  checkpoints           聊到哪一步         │
│ 案件 / 证据 │ 谁和谁   │ 临时   │ 告警    │   │  conversations         对话原文           │
│            │ 有来往   │ 缓存   │ 流水    │   │  sop_templates         调查步骤模板       │
└────────────┴──────────┴────────┴─────────┘   │  action_knowledge      哪种工具好用       │
                 │ 以后才连（M6）                │  user_profiles         分析师的习惯       │
                 ▼                             │  investigation_memory  这案子先记住的事实 │
      ┌─────────────────────────┐              └──────────────────┬───────────────────────┘
      │ 221b-go                 │                                 │ 以后才写
      │ 现在真正办事的柜台        │                                 ▼
      │ 案子在内存里             │              ┌──────────────────────────────────────────┐
      │ HTTP :8000              │   目标路径    │ 221b-ai-agent                             │
      │ gRPC :9000              │ ◄─────────► │ 现在只会把你说的话回声（:7000）              │
      │ Agent 门 :8100          │  还没接上    │ 以后才用 LangGraph，笔记写进右边那本子       │
      └────────────┬────────────┘              └──────────────────────────────────────────┘
                   │ 案件/图谱走柜台主路径                         ▲
                   ▼                            Copilot ◄────────┤（目标，还没接上）
      ┌─────────────────────────┐──────────────────────────────►│
      │ 221b-web  调查白板       │
      │ Vue 3，打开 :5173        │
      └─────────────────────────┘

现场能跟着剧本查案子的是 221b-go/cmd/agent-sim，不是上面的 Python。
```

```
┌─────────────────────────────────────────────────────────────────────┐
│                         浏览器 (:5173)                                │
│                       221b-web (Vue 3)                               │
│   ┌─────────────┬─────────────┬─────────────┬─────────────┐         │
│   │ 案件列表     │ 证据管理     │ 图谱可视化   │ AI Copilot   │         │
│   └─────────────┴─────────────┴─────────────┴─────────────┘         │
└────────────┬───────────────────────────────┬─────────────────────────┘
             │ HTTP/SSE（案件/图谱/证据）       │ Copilot ↔ :7000（目标）
             ▼                               ▼
┌────────────▼────────────────────────────────────────────────────────┐
│                    221b-go (:8000) - Go 后端                         │
│  ┌───────────────────────────────────────────────────────────────┐  │
│  │  HTTP/gRPC Server (Kratos)                                     │  │
│  │    ├─ JWT Auth        ├─ RLS (Row Level Security)             │  │
│  │    └─ Rate Limit      └─ Audit Logging                        │  │
│  ├───────────────────────────────────────────────────────────────┤  │
│  │  Service Layer (DTO ↔ DO)                                     │  │
│  │    ├─ AdlerService    ├─ GraphService                         │  │
│  │    ├─ CopilotService  └─ EvidenceService                      │  │
│  ├───────────────────────────────────────────────────────────────┤  │
│  │  Biz Layer (Domain Logic + Repo Interface)                    │  │
│  │    ├─ AdlerUseCase    ├─ GraphUseCase                         │  │
│  │    ├─ AgentGateway    └─ BankAdapter (External API)           │  │
│  ├───────────────────────────────────────────────────────────────┤  │
│  │  Data Layer (Repository Implementation)                       │  │
│  │    ├─ AdlerCaseRepo (PG)  ├─ GraphRepo (Neo4j)               │  │
│  │    ├─ AlertSeenRepo (Redis) └─ EventStore (Audit)            │  │
│  └───────────────────────────────────────────────────────────────┘  │
└────────┬────────────┬────────────┬────────────┬─────────────────────┘
         │            │            │            │                     │
         │◄─ MCP ──► │ SQL        │ Cypher     │ Cache/Lock            │
         │  (HTTP)   │            │            │                     ▼
┌────────▼─────┐  ┌───▼───────┐  ┌─▼───────┐  ┌─▼─────────┐
│  AI-Agent    │◄───────────────────────────────────────────────────────┘
│   (:7000)    │  │PostgreSQL │  │ Neo4j   │  │  Redis    │
│              │  │  (:5432)  │  │ (:7687) │  │  (:6379)  │
│  Python      │  │ Business  │  │ Graph   │  │ Cache +   │
│  LangGraph   │  │   DB      │  │  DB     │  │   Lock    │
│  + MCP       │  │           │  │         │  │           │
└──────┬───────┘  └───────────┘  └─────────┘  └───────────┘
       │
       │ Checkpoint/Memory
       │
┌──────▼────────────────────────────────────────────────┐
│      PostgreSQL (:5433) - Agent DB                    │
│  ├─ checkpoints (LangGraph状态)                       │
│  ├─ conversations (对话历史)                          │
│  ├─ entity_merge_suggestions (AI归并建议)             │
│  └─ investigation_sessions (调查会话)                 │
└───────────────────────────────────────────────────────┘

┌──────────────────────────────────────────────────────────┐
│               消息中间件 (生产环境)                        │
│  ┌──────────────┐  ┌──────────────┐                     │
│  │    Kafka     │  │  RabbitMQ    │                     │
│  │  (:9092)     │  │  (:5672)     │                     │
│  │  告警数据流   │  │  任务队列     │                     │
│  │  (Alert流)   │  │  (异步任务)   │                     │
│  └──────────────┘  └──────────────┘                     │
│                                                          │
│  Demo环境: HTTP POST代替Kafka, 同步调用代替RabbitMQ       │
└──────────────────────────────────────────────────────────┘
```

---


## 📚 文档导航

| 文档 | 用途 | 优先级 |
|-----|------|--------|
| **[START_HERE.md](START_HERE.md)** | 30分钟快速上手 | ⭐⭐⭐ |
| **[WHAT_TO_DO_NEXT.md](WHAT_TO_DO_NEXT.md)** | 具体任务清单 | ⭐⭐⭐ |
| [INDEX.md](INDEX.md) | 所有文档索引 | ⭐ |
| [数据库方案.md](数据库方案.md) | 数据库设计 | ⭐⭐ |
| [221b调查白板前端.md](221b调查白板前端.md) | 前端规范 | ⭐⭐ |

**子项目文档**:
- `221b-go/opus-5.5-complete.md` - Go 完整规范
- `221b-web/IMPLEMENTATION_STATUS.md` - 前端功能清单
- `221b-web/DEEP_VALIDATION_REPORT.md` - 前端校验报告

**已归档** (不急着看):
- `docs/archive/` - 旧的时间线、检查表等过程文档

---

## 🛠️ 常用命令

```bash
# 数据库管理
make dev      # 启动所有数据库
make status   # 查看状态
make info     # 显示连接信息
make verify   # 验证数据
make down     # 停止所有

# 数据库连接
make psql     # PostgreSQL CLI
make cypher   # Neo4j CLI
make redis    # Redis CLI

# 开发辅助
make logs     # 查看所有日志
make clean    # 清理数据卷（慎用）
```

---

## 🎯 系统架构速览

```
浏览器 (:5173) - 221b-web (Vue 3)
      ↓ HTTP + SSE
221b-go (:8000) - Go 后端
      ├→ Agent门 (:8100)
      │    ↓
      │  agent-sim (:7000) → 【待替换为 Python Agent】
      │
      └→ 数据库集群
         ├─ Business DB (现在用内存，待切换)
         │  ├─ PostgreSQL :5432  (案件/证据)
         │  ├─ Neo4j :7687       (图数据)
         │  ├─ Redis :6379       (缓存)
         │  └─ Redpanda :9092    (事件流)
         │
         └─ Agent DB (已就绪，待Python Agent连接)
            └─ PostgreSQL :5433  (checkpoints/conversations/sop)
```

---

## 🆘 快速问题排查

### 数据库连不上？
```bash
make status  # 检查状态
make down && make dev  # 重启
```

### 后端启动失败？
```bash
# 检查环境变量
export B221_DEV_JWT_SECRET=dev
export B221_DEV_LOGIN=1

# 检查端口占用
lsof -i :8000
lsof -i :7000
```

### 前端看不到数据？
```bash
# 检查后端
curl http://127.0.0.1:8000/healthz

# F12 查看 Network 面板
# 确认已用 Ingest 用户灌入告警
```

---

## 📖 更多信息

- **完整文档索引**: [INDEX.md](INDEX.md)
- **开发任务清单**: [WHAT_TO_DO_NEXT.md](WHAT_TO_DO_NEXT.md)
- **数据库 Schema**: [数据库方案.md](数据库方案.md)

---

**准备开始？打开 [START_HERE.md](START_HERE.md) 开始 30 分钟快速上手！** 🚀
