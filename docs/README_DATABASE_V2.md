# 221b 数据库架构 v2.0 - 文档导航

> **重构完成日期**：2026-11-21  
> **核心改进**：支持完整的告警→调查→审批业务闭环

---

## 📚 文档清单

### 1️⃣ 快速开始（5分钟了解）
**文件**：[数据库快速开始.md](./数据库快速开始.md)

**适合**：
- 首次了解架构的人
- 面试前快速复习
- 需要快速搭建环境

**内容**：
- 一句话总结
- 核心设计原则（5条）
- 核心数据表（12张）
- 完整流程（7步）
- 安全边界
- 快速启动命令

---

### 2️⃣ 完整Schema设计（技术参考）
**文件**：[数据库方案_v2.md](./数据库方案_v2.md)

**适合**：
- 编写代码时查阅
- 理解表结构细节
- 编写SQL查询

**内容**：
- 双数据库架构图
- Business DB完整Schema（14张表）
- Agent DB完整Schema（6张表）
- 关键查询示例
- 权限与安全机制
- Demo实现建议

**关键亮点**：
```sql
-- Business DB核心表
- roles, users, role_tool_permission (权限体系)
- tenants (多租户)
- cases ⭐ (案件卷宗)
- alerts, orders (告警、交易)
- evidences ⭐ (万能证据表)
- graph_nodes, graph_edges (证据图)
- audit_events ⭐ (审计日志)
- bank_adapter_configs, radix_api_configs (外部适配器)
- case_reviews (审核记录)

-- Agent DB核心表
- checkpoints (LangGraph会话)
- task_records (任务记录)
- entity_merge_suggestions ⭐ (归并建议)
- investigation_sessions (调查会话)
```

---

### 3️⃣ 实施指南（一步步搭建）
**文件**：[数据库实施指南_v2.md](./数据库实施指南_v2.md)

**适合**：
- 实际搭建数据库
- DevOps部署
- 环境配置

**内容**：
- Docker Compose配置
- Schema SQL脚本
- 种子数据SQL脚本
- 验证脚本
- 常见问题排查

**执行步骤**：
```bash
# 1. 启动双数据库
cd deploy
docker-compose up -d

# 2. 一键初始化
cd ..
./scripts/init-databases.sh

# 3. 验证
./scripts/verify-business-db.sh
./scripts/verify-agent-db.sh
```

**连接信息**：
```
Business DB: localhost:5432, 用户: b221, 库: 221b_business
Agent DB:    localhost:5433, 用户: agent, 库: 221b_agent
```

---

### 4️⃣ 重构说明（设计原理）
**文件**：[数据库重构说明.md](./数据库重构说明.md)

**适合**：
- 理解设计思路
- 面试时讲解架构
- Code Review

**内容**：
- 重构前的问题
- 重构后的改进
- 完整业务流程（7个阶段，含Mermaid图）
- 安全机制详解
- 关键数据表说明
- Demo实现优先级
- 面试话术参考

**核心流程**：
```
1. 告警流入（Go处理）
2. Agent判断补查（AI分析）
3. Go执行外部查询（Go处理）
4. Agent生成归并建议（AI分析）
5. 人工确认归并（人工操作）
6. Agent生成报告草稿（AI生成）
7. MLRO审批结案（人工操作）
```

---

## 🎯 根据场景选择文档

### 场景1：我是新人，第一次了解这个架构
👉 先看：[数据库快速开始.md](./数据库快速开始.md)  
⏱️ 时间：5分钟

### 场景2：我要搭建开发环境
👉 看：[数据库实施指南_v2.md](./数据库实施指南_v2.md)  
⏱️ 时间：30分钟

### 场景3：我要编写Go代码，需要查表结构
👉 看：[数据库方案_v2.md](./数据库方案_v2.md)  
💡 建议：在IDE旁边打开，边写代码边查阅

### 场景4：我要面试，需要讲解架构
👉 看：[数据库重构说明.md](./数据库重构说明.md)  
💡 重点：完整流程图 + 面试话术参考

### 场景5：我要做Code Review
👉 看：[数据库重构说明.md](./数据库重构说明.md) 的"安全机制详解"  
💡 检查：Agent是否绕过安全边界、审计是否完整

---

## 🔑 核心概念速查

### Agent定位
```
✅ 可以：分析案件、判断补查、生成草稿、输出建议
❌ 不能：直接写DB、执行审批、编造证据、直接改图
```

### 双数据库职责
```
Business DB: Go独占写入，案件/证据/图/审计
Agent DB:    Agent工作区，会话/建议草稿
```

### 安全边界
```
Agent → MCP API → Go鉴权 → 执行操作 → Business DB + 审计
```

### 人在回路
```
实体归并: AI建议 → 人确认 → Go执行
审批签字: SubmitReview → 只给MLRO → 不在Agent白名单
```

### 审计轨迹
```
audit_events: 同一事务 + operator_kind + before/after快照
```

---

## 📊 数据表关系图（简化版）

```
Business DB:
┌──────────────────────────────────────┐
│ users ←─ role_tool_permission ─→ roles
│   ↓
│ cases ⭐
│   ├─→ alerts (多对一)
│   ├─→ orders (一对多)
│   ├─→ evidences ⭐ (一对多)
│   ├─→ graph_nodes (一对多)
│   │    └─→ graph_edges (节点连边)
│   ├─→ case_reviews (一对多)
│   └─→ audit_events ⭐ (一对多)
│
│ bank_adapter_configs (配置)
│ radix_api_configs (配置)
└──────────────────────────────────────┘

Agent DB:
┌──────────────────────────────────────┐
│ checkpoints (会话)
│ task_records (任务)
│ entity_merge_suggestions ⭐ (归并建议)
│ investigation_sessions (调查会话)
└──────────────────────────────────────┘

软关联: case_id
```

---

## 🛠️ 常用命令

### 启动数据库
```bash
cd deploy
docker-compose up -d
```

### 停止数据库
```bash
docker-compose down
```

### 重置数据库（删除所有数据）
```bash
docker-compose down -v
docker-compose up -d
```

### 查看日志
```bash
docker logs 221b-business-postgres
docker logs 221b-agent-postgres
```

### 连接数据库（psql）
```bash
# Business DB
psql -h localhost -p 5432 -U b221 -d 221b_business

# Agent DB
psql -h localhost -p 5433 -U agent -d 221b_agent
```

### 执行SQL文件
```bash
# Business DB
psql -h localhost -p 5432 -U b221 -d 221b_business -f your-script.sql

# Agent DB
psql -h localhost -p 5433 -U agent -d 221b_agent -f your-script.sql
```

---

## 🎓 面试准备（3个核心问题）

### Q1: Agent可以做什么判断？

**回答**（30秒版）：
```
Agent可以做三类判断：
1️⃣ 补查决策：分析案件识别缺失信息，通过MCP调用Go的外部接口工具
2️⃣ 实体归并建议：分析证据图，输出归并建议，但不直接修改图
3️⃣ 调查报告生成：汇总证据生成风险摘要和SAR草稿，每处必须引用evidence_id

关键：Agent只输出建议和指令，真正的写操作由Go执行。
```

### Q2: Agent绝对不能做什么？

**回答**（30秒版）：
```
Agent有四个严格禁止：
1️⃣ 不能直接操作数据库：必须通过MCP调用Go
2️⃣ 不能编造证据：所有evidence_id必须来自Go返回
3️⃣ 不能执行审批：SubmitReview工具不在Agent白名单
4️⃣ 不能直接修改图：实体归并必须人工确认后Go执行

核心：Go是安全边界，Agent只是外部调用方。
```

### Q3: 如何保证审计可追溯？

**回答**（30秒版）：
```
三层审计机制：
1️⃣ 业务操作与audit_events同一事务，保证一致性
2️⃣ operator_kind区分human/agent/system，清楚追溯操作者
3️⃣ before_state/after_state记录变更快照，满足监管可回溯

所有关键操作（立案、外部调用、图归并、审批）完整留痕。
```

---

## 🚦 状态机（cases.state）

```
pending
  ↓ StartInvestigation
running (Agent工作中)
  ↓ UpdateCaseDraft
waiting_human (等待人工审核)
  ↓ SubmitReview (MLRO签字)
done (已结案)

注意：
- 状态流转由Go控制，Agent不能直接修改state
- Agent写回草稿后，Go自动将状态改为waiting_human
```

---

## 📞 技术支持

**文档维护**：Claude Opus 5.5  
**重构日期**：2026-11-21  
**适用场景**：221b AML调查系统 Demo + 面试准备

---

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
