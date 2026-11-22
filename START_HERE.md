# 🚀 START HERE - 221b 快速开发指南

> ⏱️ **你只有几小时？从这里开始！**

---

## 📍 当前状态

### ✅ 已完成（可以直接用）
- 221b-go 后端 (M0-M5) - 内存存储，所有 API 就绪
- 221b-web 前端 - Vue 3，完整实现 P0/P1/P2
- agent-sim - Go 模拟器，模拟 LangGraph agent
- 数据库集群 - PostgreSQL, Neo4j, Redis, Redpanda 已运行

### 🔄 接下来要做（你的任务）
1. **Go 后端连接真实数据库**（从内存切换到 PG/Neo4j）
2. **Python Agent 开发**（LangGraph + MCP）
3. 全链路集成测试

---

## 🎯 30分钟快速启动

### Step 1: 检查数据库（2分钟）

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore

# 检查所有数据库是否运行
make status

# 如果没运行，一键启动
make dev
```

### Step 2: 启动后端 + agent-sim（3分钟）

```bash
# 终端1 - Go 后端
cd 221b-go
export B221_DEV_JWT_SECRET=dev
export B221_DEV_LOGIN=1
go run ./cmd/b221 -conf ./configs

# 终端2 - Agent 模拟器
cd 221b-go
go run ./cmd/agent-sim
# 看到 "Agent simulator listening on :7000" 即成功
```

### Step 3: 启动前端（2分钟）

```bash
# 终端3
cd 221b-web
npm install  # 首次需要
npm run dev
# 打开 http://127.0.0.1:5173
```

### Step 4: 验证（5分钟）

1. **登录**: 点击 "Alice (analyst+mlro)"
2. **灌数据**: 切换到 "Ingest" 用户 → 点击 "灌一条演示告警"
3. **查看案件**: 切换回 Alice → 左侧列表选案件
4. **开始调查**: 点击底部 "开始调查" 按钮
5. **观察事件流**: 右侧 EventFeed 应显示实时事件

✅ **如果看到事件流出现，说明全链路已跑通！**

---

## 📁 文档导航（按优先级）

### 🔥 立即需要看的

| 文档 | 用途 | 阅读时间 |
|-----|------|---------|
| **本文件 (START_HERE.md)** | 快速上手 | 5min ⭐ |
| **WHAT_TO_DO_NEXT.md** | 具体开发任务列表 | 10min ⭐⭐⭐ |
| **docs/architecture.md** | 系统架构图 | 3min |

### 📖 开发时查阅

| 文档 | 用途 | 何时看 |
|-----|------|--------|
| `221b-go/opus-5.5-complete.md` | Go 后端完整规范 | 改 Go 代码时 |
| `221b-web/IMPLEMENTATION_STATUS.md` | 前端功能清单 | 改前端时 |
| `数据库方案.md` | 数据库设计 | 接入数据库时 |
| `221b调查白板前端.md` | 前端规范 | 前端问题调试 |

### 🗄️ 存档（不急着看）

这些文档是过程记录，可以忽略：
- ❌ `24小时开发方案.md` - 旧的时间表
- ❌ `实施时间线_TIMELINE.md` - 已过时
- ❌ `快速参考_QUICKREF.md` - 太啰嗦
- ❌ `数据库实施指南_for_Grok.md` - 给 AI 看的
- ❌ `更新总结_SUMMARY.md` - 历史记录
- ❌ `CHECKLIST.md` - 冗余检查表

---

## 🎯 你的开发路线图

### 第1小时：熟悉现有系统

- [ ] 运行完整演示（上面的 Step 1-4）
- [ ] 阅读 `WHAT_TO_DO_NEXT.md` 了解任务
- [ ] 查看 `docs/architecture.md` 理解架构
- [ ] 打开 DBeaver 查看数据库结构

### 第2-3小时：Go 后端接入数据库

**目标**: 把 `221b-go` 从内存存储切换到 PostgreSQL + Neo4j

**文件位置**: `221b-go/internal/data/`

**关键任务**:
1. 实现 `CaseRepo` 的 PG 版本（替换 memory）
2. 实现 `GraphRepo` 的 Neo4j 版本
3. 运行测试确保兼容

**参考**:
- 数据库连接信息: `make info`
- Schema: `数据库方案.md` § 3.1
- 当前内存实现: `221b-go/internal/data/memory/`

### 第4-5小时：Python Agent 开发

**目标**: 实现真正的 LangGraph Agent（替换 agent-sim）

**新目录**: `221b-ai-agent/`

**关键任务**:
1. 设置 LangGraph + MCP 客户端
2. 实现 5 个 MCP 工具调用
3. 实现 checkpointer（thread_id = case_id）
4. 连接到 Agent Database (:5433)

**参考**:
- agent-sim 的行为: `221b-go/opus-5.5-complete.md` § 7
- MCP 工具定义: `221b-go/internal/mcphandler/tools.go`

### 第6小时：集成测试

- [ ] 用真 Python Agent 替换 agent-sim
- [ ] 端到端测试完整调查流程
- [ ] 修复发现的问题

---

## 🆘 常见问题速查

### Q: 数据库连不上？

```bash
# 检查状态
make status

# 重启数据库
make down
make dev
```

### Q: 后端启动报错？

```bash
# 检查是否设置环境变量
export B221_DEV_JWT_SECRET=dev
export B221_DEV_LOGIN=1

# 检查端口占用
lsof -i :8000
lsof -i :7000
```

### Q: 前端看不到数据？

1. 检查后端是否运行: `curl http://127.0.0.1:8000/healthz`
2. 检查是否已灌数据: 用 Ingest 用户灌告警
3. F12 查看 Network 面板看 API 错误

### Q: 找不到某个功能的代码？

```bash
# 在 Go 代码中搜索
cd 221b-go
grep -r "关键词" internal/

# 在前端代码中搜索
cd 221b-web
grep -r "关键词" src/
```

---

## 📊 系统架构速览

```
┌─────────────────────────────────────────┐
│   浏览器 (:5173)                         │
│   221b-web (Vue 3)                      │
└────────────┬────────────────────────────┘
             │ HTTP + SSE
             ▼
┌─────────────────────────────────────────┐
│   221b-go (:8000)                       │
│   • REST API                            │
│   • SSE Event Stream                    │
│   • Agent 门 (:8100)                    │
└─────┬───────────────────────┬───────────┘
      │                       │
      ▼                       ▼
┌──────────────┐      ┌──────────────────┐
│ agent-sim    │      │ 数据库集群        │
│ (:7000)      │      │ • PG :5432       │
│              │      │ • Neo4j :7687    │
│ 【待替换】    │      │ • Redis :6379    │
│   ↓          │      │ • Redpanda       │
│ Python Agent │      └──────────────────┘
│ (LangGraph)  │
└──────────────┘
```

---

## 🔧 开发工具

### 必备工具
- ✅ Go 1.26+
- ✅ Node.js 18+
- ✅ Python 3.11+
- ✅ DBeaver (数据库客户端)
- ✅ Postman/curl (API 测试)

### IDE 推荐
- **Go**: VSCode + Go 插件
- **Vue**: VSCode + Volar 插件
- **Python**: VSCode + Python 插件

### 调试技巧

**Go 后端**:
```bash
# 查看日志
go run ./cmd/b221 -conf ./configs 2>&1 | tee app.log

# 运行单个测试
go test -v ./internal/biz/adler/... -run TestOpenOrAppend
```

**前端**:
- F12 → Network 面板查看 API 调用
- F12 → Console 查看错误
- Vue DevTools 查看组件状态

**数据库**:
```bash
# PostgreSQL
psql -h localhost -p 5432 -U b221user -d b221_business

# Neo4j
cypher-shell -a bolt://localhost:7687 -u neo4j -p b221graph
```

---

## 🎉 成功标志

当你完成开发后，应该能做到：

1. ✅ 前端登录 → 灌告警 → 开始调查 → 看到完整事件流
2. ✅ 数据持久化到 PostgreSQL（重启后端数据还在）
3. ✅ 图数据存储在 Neo4j（可以用 Cypher 查询）
4. ✅ Python Agent 完整执行调查流程
5. ✅ 审计链完整（VerifyAudit 返回 ok=true）

---

## 📞 获取帮助

**查看日志**:
```bash
# 后端日志
cd 221b-go && go run ./cmd/b221 -conf ./configs

# 数据库日志
docker-compose logs -f postgres
docker-compose logs -f neo4j
```

**查看文档**:
- 本目录的 `WHAT_TO_DO_NEXT.md`
- 221b-go/opus-5.5-complete.md
- 221b-web/DEEP_VALIDATION_REPORT.md

---

**下一步**: 打开 `WHAT_TO_DO_NEXT.md` 查看详细任务清单！ 🚀
