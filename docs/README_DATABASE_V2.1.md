# 221b 数据库架构 v2.1 - 数据来源标注版

> **最新更新**：2026-11-21  
> **核心改进**：明确每个字段的数据来源（AI/人工/系统代码）

---

## 🎯 v2.1版本更新内容

### 核心改进

```
✅ 每个表都标注了字段的数据来源（🤖 AI / 👤 人工 / ⚙️ 系统 / 🔄 混合）
✅ cases表明确state由Go控制，草稿由AI生成
✅ evidences表明确7种source的来源和content结构
✅ graph_nodes表明确display_name的归并流程
✅ audit_events表明确operator_kind的区分逻辑
✅ entity_merge_suggestions表明确完整生命周期
✅ 新增完整数据流追踪示例（告警→结案7步）
✅ 新增数据来源速查表（面试专用）
```

---

## 📚 文档清单（按使用场景）

### 🚀 场景1：快速了解（5分钟）

**文档**：[数据库快速开始.md](./数据库快速开始.md)

**内容**：
- 一句话总结
- 核心设计原则（5条）
- 核心数据表（12张）
- 完整流程（7步）
- 快速启动命令

---

### 🔧 场景2：中间件架构（必读）⭐ 新增

**文档**：[中间件架构方案.md](./中间件架构方案.md) ⭐ 新增

**内容**：
- Kafka / RabbitMQ / Redis 职责边界
- 生产环境 vs Demo环境对比
- 缓存策略（Cache-Aside模式）
- 分布式锁设计
- 面试话术（为什么选Kafka不选RabbitMQ）
- 完整代码示例

**使用方式**：理解三个中间件的分工，Grok开发前必读

---

### 🎯 场景3：面试准备（必看）⭐

#### 文档A：数据来源速查表（3分钟速查）

**文档**：[数据来源速查表.md](./数据来源速查表.md) ⭐ 新增

**内容**：
- 核心表字段速查（cases/evidences/graph_nodes/audit_events）
- 快速判断方法（3个问题）
- 典型场景速查（7个场景）
- 面试话术模板（3个标准回答）

**使用方式**：面试前打印出来，对照复习

---

#### 文档B：数据来源标注版（详细版）

**文档**：[数据库方案_v2.1_数据来源标注版.md](./数据库方案_v2.1_数据来源标注版.md) ⭐ 新增

**内容**：
- 每个表的字段数据来源标注
- 详细的数据流追踪示例
- 数据来源总结表
- 面试要点（3个关键问题）

**使用方式**：理解"谁产生了这个数据"

---

#### 文档C：优化说明（对比版）

**文档**：[数据库方案优化说明.md](./数据库方案优化说明.md) ⭐ 新增

**内容**：
- v2.0 vs v2.1 对比
- 关键表的改进说明
- 优化完成检查清单

**使用方式**：快速了解v2.1的改进点

---

### 🔧 场景3：搭建环境

**文档**：[数据库实施指南_v2.md](./数���库实施指南_v2.md)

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

---

### 💻 场景4：编写代码

**文档**：[数据库方案_v2.md](./数据库方案_v2.md)

**内容**：
- 完整的Schema设计（14张Business表 + 6张Agent表）
- 关键查询示例
- 权限与安全机制
- Demo实现建议

**使用方式**：在IDE旁边打开，边写代码边查阅

---

### 📖 场景5：理解设计

**文档**：[数据库重构说明.md](./数据库重构说明.md)

**内容**：
- 重构前的问题
- 重构后的改进
- 完整业务流程（7个阶段，含Mermaid图）
- 安全机制详解
- Demo实现优先级
- 面试话术参考

---

### ✅ 场景6：实施检查

**文档**：[数据库实施检查清单.md](./数据库实施检查清单.md)

**内容**：
- 95项检查清单
- 10个阶段
- 常见问题排查
- 最终检查

---

## 🔑 核心概念速查

### 数据来源分类

```
🤖 AI生成     由Python Agent通过LLM推理生成
👤 人工操作    由分析师/MLRO通过前端界面操作
⚙️ 系统代码    由Go后端业务逻辑自动生成
🔄 混合来源    多个来源协作产生
```

### 核心表数据来源

| 表名 | 主要数据来源 | 关键字段 |
|------|-------------|---------|
| **cases** | ⚙️ 系统 + 🤖 AI | state(⚙️)、risk_suggestion(🤖)、report_draft(🤖) |
| **evidences** | ⚙️ 系统 | source(⚙️)、source_id(⚙️)、review_status(🔄) |
| **graph_nodes** | ⚙️ 系统 + 🤖 AI + 👤 人工 | display_name(🔄归并) |
| **audit_events** | ⚙️ 系统 | operator_kind(⚙️)、action(⚙️) |
| **entity_merge_suggestions** | 🤖 AI + 👤 人工 | reason(🤖)、review_status(🔄) |

### 快速判断方法

**问题1：这个字段是AI填的吗？**
```
看字段名：suggestion / draft / reason / confidence → 大概率AI
看表名：在Agent DB中 → 大概率AI
看描述：说明Agent生成 → 确定是AI
```

**问题2：这个字段需要人工确认吗？**
```
看字段名：reviewed / decision / comment → 大概率人工
看状态：有pending/approved/rejected → 需要人工
看流程：AI建议 → 人工确认 → Go执行 → 需要人工
```

**问题3：这个操作是谁触发的？**
```
看audit_events.operator_kind：
  human  → 人工点击按钮
  agent  → Agent通过MCP调用
  system → Kafka消费或定时任务
```

---

## 🔄 完整数据流（速记版）

```
1️⃣ 告警流入
   ⚙️ 银行系统 → Kafka → Go → INSERT cases/alerts/orders/graph

2️⃣ Agent判断补查
   🤖 Agent分析 → 缺少KYC → MCP CallBankAdapter

3️⃣ Go执行外部查询
   ⚙️ Go调用bank_adapter → INSERT evidences (source_id可追溯)

4️⃣ Agent生成归并建议
   🤖 Agent识别名字变体 → INSERT entity_merge_suggestions (pending)

5️⃣ 人工确认归并
   👤 分析师点击确认 → ⚙️ Go更新graph_nodes → approved

6️⃣ Agent生成报告草稿
   🤖 Agent生成 → ⚙️ Go更新cases (risk_suggestion) → state=waiting_human

7️⃣ MLRO审批结案
   👤 MLRO批准 → ⚙️ Go更新cases (state=done)
```

---

## 🎓 面试要点（3个核心问题）

### Q1: cases.risk_suggestion是谁填的？

**30秒回答**：
```
🤖 AI生成。Agent分析案件后生成风险摘要，必须引用evidence_id，
通过MCP UpdateCaseDraft调用Go写入。Go同时自动更新state=waiting_human。
审计记录operator_kind=agent。

关键：Agent不能直接修改cases表。
```

---

### Q2: graph_nodes.display_name会被修改吗？

**30秒回答**：
```
会，但必须经过"🤖 AI建议 → 👤 人工确认 → ⚙️ Go执行"三步。

初始值从Alert提取。Agent识别名字变体后写入entity_merge_suggestions
（Agent DB）。分析师点击"确认归并"，Go才更新graph_nodes。
审计记录operator_kind=human。

关键：Agent不能直接修改图节点。
```

---

### Q3: 如何区分操作是人工还是AI？

**30秒回答**：
```
看audit_events.operator_kind三个值：

human  👤 人工操作（从JWT token识别user_id）
agent  🤖 AI操作（从MCP委托token识别）
system ⚙️ 系统自动（Kafka消费或定时任务）

所有关键操作都写audit_events，与业务操作同一事务。
```

---

## 🚀 快速启动

### 启动数据库

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore
./scripts/init-databases.sh
```

### 连接信息

```
Business DB: postgresql://b221:dev-password@localhost:5432/221b
Agent DB:    postgresql://agent:agent-password@localhost:5433/221b_agent
Redis DB 0:  redis://localhost:6379/0
Redis DB 1:  redis://localhost:6379/1
```

### 验证

```bash
./scripts/verify-business-db.sh
./scripts/verify-agent-db.sh
```

---

## 📊 文档版本历史

| 版本 | 日期 | 主要更新 |
|------|------|---------|
| v2.0 | 2026-11-21 早 | 双数据库架构、完整业务流程、Go安全边界 |
| v2.1 | 2026-11-21 晚 | **数据来源标注、速查表、面试话术** |

---

## 🎯 下一步

### 已完成
- ✅ 双数据库架构设计
- ✅ 完整Schema + 种子数据
- ✅ 数据来源标注
- ✅ 面试准备文档

### 待完成（你的任务）
- [ ] 执行数据库初始化
- [ ] Go后端开发（MCP Server + biz + data）
- [ ] Python Agent开发（LangGraph + MCP Client）
- [ ] 前端开发（案件列表、详情、归并审核、审批）

---

## 📞 技术支持

**文档维护**：Claude Opus 5.5  
**最新更新**：2026-11-21  
**适用场景**：221b AML调查系统 Demo + 面试准备

---

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
