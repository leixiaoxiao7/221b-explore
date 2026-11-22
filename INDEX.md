# 📚 文档索引

> 所有文档的导航页，让你快速找到需要的信息

---

## 🔥 立即开始

| 文档 | 用途 | 优先级 |
|-----|------|--------|
| **[START_HERE.md](START_HERE.md)** | 30分钟快速启动指南 | ⭐⭐⭐ |
| **[WHAT_TO_DO_NEXT.md](WHAT_TO_DO_NEXT.md)** | 具体开发任务清单 | ⭐⭐⭐ |

---

## 📖 核心文档

### 系统级

| 文档 | 内容 | 何时查阅 |
|-----|------|---------|
| [README.md](README.md) | 项目总览 + 快速命令 | 第一次接触项目 |
| [docs/architecture.md](docs/architecture.md) | 系统架构图 | 理解整体设计 |
| [数据库方案.md](数据库方案.md) | 双数据库设计 | 接入数据库时 ⭐⭐ |
| [221b单工程与消息选型.md](221b单工程与消息选型.md) | 技术选型说明 | 了解架构决策 |

### 221b-go 后端

| 文档 | 内容 | 何时查阅 |
|-----|------|---------|
| [221b-go/opus-5.5-complete.md](221b-go/opus-5.5-complete.md) | **完整开发规范** | 修改 Go 代码时 ⭐⭐⭐ |
| [221b-go/README.md](221b-go/README.md) | Go 快速开始 | 首次运行后端 |
| [221b-go/AGENTS.md](221b-go/AGENTS.md) | 代码规范 | 编写新代码时 |
| [221b-go/M5_COMPLETION_SUMMARY.md](221b-go/M5_COMPLETION_SUMMARY.md) | M5 完成报告 | 了解当前状态 |

### 221b-web 前端

| 文档 | 内容 | 何时查阅 |
|-----|------|---------|
| [221b-web/README.md](221b-web/README.md) | 前端快速开始 | 首次运行前端 |
| [221b-web/IMPLEMENTATION_STATUS.md](221b-web/IMPLEMENTATION_STATUS.md) | 功能完整度清单 | 了解前端能力 ⭐⭐ |
| [221b-web/DEEP_VALIDATION_REPORT.md](221b-web/DEEP_VALIDATION_REPORT.md) | 深度校验报告 | 前端问题调试 |
| [221b调查白板前端.md](221b调查白板前端.md) | 前端完整规范 | 修改前端时 ⭐⭐ |

### 221b-ai-agent

| 文档 | 内容 | 何时查阅 |
|-----|------|---------|
| [docs/ai-agent-capabilities.md](docs/ai-agent-capabilities.md) | Agent 五项能力（含分析智囊） | 做 M7 / 写 Agent 时 ⭐⭐ |
| [docs/Agent数据库方案.md](docs/Agent数据库方案.md) | Agent 库 Schema 与演进 | 接 Checkpointer / RAG 时 |
| [221b-ai-agent/README.md](221b-ai-agent/README.md) | Python 服务骨架与启动 | 首次跑 `:7000` |

### 数据库相关

| 文档 | 内容 | 何时查阅 |
|-----|------|---------|
| [数据库方案.md](数据库方案.md) | Schema 设计 | 写数据库代码时 ⭐⭐⭐ |
| [数据库实施指南_for_Grok.md](数据库实施指南_for_Grok.md) | 实施步骤 | 配置数据库时 |
| [docs/dbeaver-connections.md](docs/dbeaver-connections.md) | DBeaver 连接配置 | 连接数据库工具 |

---

## 📦 实用脚本

| 脚本 | 用途 |
|-----|------|
| `scripts/seed-full-data.sh` | 灌入完整种子数据 |
| `scripts/clone-repos.sh` | 克隆所有子仓库 |
| `Makefile` | 常用命令快捷方式 |

**常用命令**:
```bash
make dev      # 启动所有数据库
make status   # 查看数据库状态
make info     # 显示连接信息
make verify   # 验证数据库
make psql     # 连接 PostgreSQL
make cypher   # 连接 Neo4j
make down     # 停止所有数据库
```

---

## 🗄️ 存档文档

这些文档是历史记录，可以忽略：

- `docs/archive/24小时开发方案.md` - 旧的时间表
- `docs/archive/实施时间线_TIMELINE.md` - 已过时的时间线
- `docs/archive/快速参考_QUICKREF.md` - 被 START_HERE.md 取代
- `docs/archive/CHECKLIST.md` - 冗余检查表
- `docs/archive/更新总结_SUMMARY.md` - 历史更新记录
- `docs/archive/MONOREPO_IMPLEMENTATION_PLAN.md` - Monorepo 方案（未采用）

---

## 🎯 按场景查找

### 场景1: 我是第一次接触这个项目
1. 阅读 [START_HERE.md](START_HERE.md) (5分钟)
2. 运行快速启动命令 (10分钟)
3. 阅读 [WHAT_TO_DO_NEXT.md](WHAT_TO_DO_NEXT.md) (10分钟)

### 场景2: 我要修改 Go 后端代码
1. 查看 [221b-go/opus-5.5-complete.md](221b-go/opus-5.5-complete.md) 规范
2. 查看 [221b-go/AGENTS.md](221b-go/AGENTS.md) 代码规范
3. 参考 [数据库方案.md](数据库方案.md) Schema

### 场景3: 我要修改前端代码
1. 查看 [221b调查白板前端.md](221b调查白板前端.md) 规范
2. 查看 [221b-web/IMPLEMENTATION_STATUS.md](221b-web/IMPLEMENTATION_STATUS.md) 功能清单
3. 运行 `npm run dev` 并用 F12 调试

### 场景4: 我要连接数据库
1. 运行 `make dev` 启动数据库
2. 运行 `make info` 查看连接信息
3. 查看 [数据库方案.md](数据库方案.md) 了解 Schema
4. 参考 [WHAT_TO_DO_NEXT.md](WHAT_TO_DO_NEXT.md) 任务1

### 场景5: 我要开发 Python Agent
1. 查看 [WHAT_TO_DO_NEXT.md](WHAT_TO_DO_NEXT.md) 任务2
2. 参考 `221b-go/cmd/agent-sim/main.go` 了解行为
3. 查看 [221b-go/opus-5.5-complete.md](221b-go/opus-5.5-complete.md) § 6 M4

### 场景6: 遇到问题了
1. 查看 [START_HERE.md](START_HERE.md) 的"常见问题"
2. 运行 `make status` 检查数据库
3. 查看对应模块的 README
4. 检查日志: `docker-compose logs -f <服务名>`

---

## 📊 文档状态

| 类别 | 状态 | 说明 |
|-----|------|------|
| 快速开始 | ✅ 最新 | START_HERE.md, WHAT_TO_DO_NEXT.md |
| Go 后端 | ✅ 完整 | opus-5.5-complete.md, M5 已完成 |
| 前端 | ✅ 完整 | 深度校验完成，所有功能就绪 |
| 数据库 | ✅ 最新 | 集群已部署，Schema 已定义 |
| Agent | 🔄 开发中 | agent-sim 已完成，Python Agent 待开发 |

---

## 🔄 文档更新日志

- **2026-11-21**: 创建新文档体系
  - 新增: START_HERE.md, WHAT_TO_DO_NEXT.md, INDEX.md
  - 归档: 24小时方案、时间线等过时文档
  - 优化: README.md 简化为核心信息

- **2026-11-20**: 完成前端深度校验
  - 新增: 221b-web/DEEP_VALIDATION_REPORT.md
  - 修复: SSE 重连、Finding 显示

- **2026-11-19**: M5 完成
  - 新增: 221b-go/M5_COMPLETION_SUMMARY.md
  - 状态机、四眼原则完整实现

---

**💡 提示**: 如果不知道从哪开始，打开 [START_HERE.md](START_HERE.md) ！
