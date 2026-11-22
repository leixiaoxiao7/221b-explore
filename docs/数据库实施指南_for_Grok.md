# 数据库实施指南 - 双数据库架构版

> **重要更新**：221b 采用双数据库架构 - Business Database + Agent Database

---

## 📋 执行前检查

### 环境要求
- Docker 和 Docker Compose 已安装
- 工作目录：`/Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore`
- 端口可用：**5432**(Business DB), **5433**(Agent DB), 6379, 7474, 7687, 9092

### 文件结构（执行后创建）
```
221b-explore/
├── deploy/
│   ├── docker-compose.yaml          # Business Database 集群
│   └── db/
│       ├── schema.sql               # Business DB Schema
│       ├── seed.sql                 # Business DB 种子数据
│       └── neo4j-init.cypher
├── 221b-ai-agent/
│   └── deploy/
│       ├── docker-compose-agent.yaml    # Agent Database
│       └── db/
│           └── agent-schema.sql         # Agent DB Schema
└── scripts/
    ├── seed-full-data.sh            # Business DB 全量种子数据
    └── verify-db.sh                 # 双数据库验证
```

---

## 🚀 阶段 1：Business Database 搭建（2 小时）

**包含**: PostgreSQL (`:5432`), Neo4j, Redis, Redpanda

**已完成**: 
- ✅ `deploy/docker-compose.yaml` 已存在
- ✅ `scripts/seed-full-data.sh` 已存在

### 执行步骤

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/deploy

# 1. 启动 Business Database 集群
docker-compose up -d

# 2. 等待健康检查
sleep 30
docker-compose ps

# 3. 注入种子数据
cd ..
./scripts/seed-full-data.sh
```

### 验证

```bash
# PostgreSQL: 3 个案件
docker exec b221-postgres psql -U b221 -d 221b -c "SELECT case_id, status FROM cases;"

# Neo4j: 图谱数据
open http://localhost:7474  # neo4j / dev-password

# Redis: 会话键
docker exec b221-redis redis-cli KEYS '*'
```

**DoD**:
- ✅ 4 个容器 healthy
- ✅ PostgreSQL 有 cases, transactions, subjects, evidence, audit_events 等 8 张表
- ✅ 有 3 个演示案件、11 个主体、11 笔交易
- ✅ Neo4j 有完整图谱

---

## 🤖 阶段 2：Agent Database 搭建（1 小时）

**新建**: PostgreSQL (`:5433`) 专门给 Python Agent 使用

### 提示词给 Grok（或手动创建）

```
请在 221b-ai-agent 目录下创建 Agent Database 配置。

工作目录：/Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-ai-agent

要求：

1. 创建 deploy/docker-compose-agent.yaml
   - 服务名：postgres-agent
   - 容器名：221b-agent-postgres
   - 端口：5433:5432（避免与 Business DB 的 5432 冲突）
   - 用户：agent
   - 密码：agent-password
   - 数据库：221b_agent
   - 数据卷：agent_pg_data
   - Schema 挂载：./db/agent-schema.sql

2. 创建 deploy/db/agent-schema.sql
   包含 6 张表：
   a. checkpoints - LangGraph 会话持久化
      字段：thread_id, checkpoint_id, checkpoint JSONB, created_at
      主键：(thread_id, checkpoint_id)
   
   b. conversations - 对话历史
      字段：conversation_id, case_id, thread_id, role, content, tool_calls JSONB
   
   c. sop_templates - SOP 模板
      字段：sop_id, name, category, investigation_steps JSONB, decision_tree JSONB
   
   d. action_knowledge - 动作知识库
      字段：action_id, problem_type, tool_name, tool_params JSONB, 
            usage_count, success_count, confidence_score
   
   e. user_profiles - 用户画像
      字段：user_id, tenant_id, preferred_language, investigation_style, 
            specialization TEXT[]
   
   f. investigation_memory - 调查记忆
      字段：memory_id, case_id, thread_id, memory_type, content, 
            is_confirmed, confidence

请生成完整的 YAML 和 SQL 文件。
```

---

## 🗄️ 阶段 2：生成 PostgreSQL Schema（30 分钟）

### 提示词给 Grok

```
请生成 221b 项目的 PostgreSQL Schema 文件。

保存路径：/Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-go/deploy/db/schema.sql

要求包含以下内容（按顺序）：

1. 辅助函数：
   - update_updated_at_column() 触发器函数
   - generate_ulid() 生成 ID 函数

2. 核心表（8 张）：
   a. tenants（租户表）
      - 主键：tenant_id TEXT
      - 字段：name, tier, status, settings JSONB, created_at, updated_at
      - 索引：status
   
   b. users（用户表）
      - 主键：user_id TEXT
      - 外键：tenant_id → tenants
      - 字段：email, name, roles TEXT[], password_hash, status
      - 约束：UNIQUE(tenant_id, email)
      - 索引：tenant_id, email
   
   c. cases（案件表）
      - 主键：case_id TEXT
      - 外键：tenant_id → tenants
      - 字段：state (CHECK IN 5个状态), priority, assigned_to, run_id, risk_score, risk_suggestion, report_draft, version, created_at, updated_at, closed_at, deleted_at
      - 状态：'pending', 'investigating', 'waiting_human', 'closed_str', 'closed_fp'
      - 索引：(tenant_id, state) WHERE deleted_at IS NULL, created_at DESC, assigned_to
      - 触发器：trg_cases_updated_at
      - RLS：ENABLE ROW LEVEL SECURITY
      - 策略：tenant_isolation USING (tenant_id = current_setting('app.tenant_id', TRUE))
   
   d. alert_dedup（去重表）
      - 主键：(tenant_id, alert_id)
      - 外键：case_id → cases
      - 字段：case_id, created_at
      - 索引：case_id
   
   e. evidence（证据表）
      - 主键：evidence_id TEXT
      - 外键：case_id → cases, tenant_id → tenants
      - 字段：source (CHECK IN 6个值), source_id, kind, title, summary, details JSONB, status, reviewed_by, reviewed_at, created_at
      - 来源：'core', 'screening', 'kyc', 'case_system', 'radix', 'observation'
      - 索引：(case_id, created_at DESC), (source, source_id), (case_id, status)
   
   f. reviews（审核表）
      - 主键：review_id TEXT
      - 外键：case_id → cases, tenant_id → tenants, previous_review_id → reviews
      - 字段：actor, role, decision (CHECK IN 4个值), comment, previous_review_id, created_at
      - 决策：'approve_str', 'approve_fp', 'reject', 'request_more'
      - 索引：(case_id, created_at DESC), actor
      - 触发器：trg_four_eyes 调用 check_four_eyes()（检查连续审核不能同一人）
   
   g. investigation_actions（调查动作记录表）
      - 主键：action_id TEXT
      - 外键：case_id → cases
      - 字段：tenant_id, problem_id, problem_name, tool_name, tool_params JSONB, result (CHECK IN 3个值), output_summary, evidence_ids TEXT[], accepted, accepted_by, accepted_at, created_at
      - 结果：'success', 'failure', 'timeout'
      - 索引：(case_id, created_at DESC), (problem_id, accepted)
   
   h. audit_events（审计表）
      - 主键：event_id BIGSERIAL
      - 外键：tenant_id → tenants
      - 字段：thread_id, actor, action, target, result (CHECK IN 3个值), reason, ip_address INET, user_agent, request_id, before_state JSONB, after_state JSONB, created_at
      - 结果：'success', 'failure', 'denied'
      - 索引：(thread_id, created_at DESC), (actor, created_at DESC), created_at DESC
      - RLS：只允许 INSERT，禁止 UPDATE/DELETE
      - 策略：audit_append_only (FOR INSERT), audit_no_modify (FOR UPDATE), audit_no_delete (FOR DELETE)
      - 分区：按月分区（示例 2026_01）

3. 所有触发器、约束、RLS 策略

请直接生成完整的 SQL 文件，包含注释说明每个表的用途。
```

### 验证步骤（人工执行）
```bash
# 语法检查
psql --dry-run -f deploy/db/schema.sql

# 或使用 Docker
docker run --rm -v $(pwd)/deploy/db:/sql postgres:14 \
  psql --dry-run -f /sql/schema.sql
```

**DoD（完成标准）**：
- ✅ `schema.sql` 文件存在
- ✅ 包含 8 张表定义
- ✅ 包含所有索引、触发器、RLS 策略
- ✅ SQL 语法检查通过

---

## 🌱 阶段 3：生成种子数据（20 分钟）

### 提示词给 Grok

```
请生成 221b 项目的种子数据脚本。

保存路径：/Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-go/deploy/db/seed.sql

要求插入以下测试数据：

1. 租户（2 个）：
   - tenant_id: 'bank-hk-01', name: '香港银行 A', tier: 'enterprise', status: 'active'
   - tenant_id: 'bank-th-01', name: '泰国银行 B', tier: 'standard', status: 'active'

2. 用户（3 个）：
   bank-hk-01 下：
   - user_id: 'alice', email: 'alice@bank-hk-01.com', name: 'Alice', roles: ['analyst', 'mlro'], status: 'active'
   - user_id: 'bob', email: 'bob@bank-hk-01.com', name: 'Bob', roles: ['mlro'], status: 'active'
   
   bank-th-01 下：
   - user_id: 'charlie', email: 'charlie@bank-th-01.com', name: 'Charlie', roles: ['analyst'], status: 'active'

3. 案件（3 个）：
   bank-hk-01 下：
   - case_id: 'case-demo-1', state: 'pending', priority: 80, created_at: now() - 2 days
   - case_id: 'case-demo-2', state: 'investigating', priority: 90, assigned_to: 'alice', run_id: 'run-demo-001', created_at: now() - 1 day
   
   bank-th-01 下：
   - case_id: 'case-demo-3', state: 'waiting_human', priority: 70, assigned_to: 'charlie', created_at: now() - 12 hours

4. 证据（2 条）：
   case-demo-2 下：
   - evidence_id: 'ev-demo-001', source: 'screening', kind: 'hit', title: 'PEP 命中', summary: '政治公众人物', status: 'accepted', details: {"name": "张伟", "position": "副市长"}
   - evidence_id: 'ev-demo-002', source: 'radix', kind: 'litigation', title: '诉讼记录', summary: '民事诉讼 1 起', status: 'pending', details: {"case_no": "2023-0001", "amount": 500000}

5. 审核记录（1 条）：
   - review_id: 'rev-demo-001', case_id: 'case-demo-2', actor: 'alice', role: 'analyst', decision: 'request_more', comment: '需要更多证据', created_at: now() - 6 hours

6. 审计事件（2 条）：
   - event_id: 自增, thread_id: 'case-demo-2', actor: 'alice', action: 'start_investigation', target: 'case:case-demo-2', result: 'success'
   - event_id: 自增, thread_id: 'case-demo-2', actor: 'alice', action: 'submit_review', target: 'review:rev-demo-001', result: 'success'

请使用 INSERT INTO ... VALUES 语句，包含所有必需字段。
JSONB 字段使用单引号包裹的 JSON 字符串（例如 '{"key": "value"}'::JSONB）。
roles 字段使用 ARRAY 语法（例如 ARRAY['analyst', 'mlro']）。
```

### 验证步骤（人工执行）
```bash
# 语法检查
psql --dry-run -f deploy/db/seed.sql
```

**DoD（完成标准）**：
- ✅ `seed.sql` 文件存在
- ✅ 包含 2 租户、3 用户、3 案件、2 证据、1 审核、2 审计事件
- ✅ SQL 语法检查通过

---

## 🌐 阶段 4：生成 Neo4j 初始化脚本（20 分钟）

### 提示词给 Grok

```
请生成 221b 项目的 Neo4j 初始化脚本。

保存路径：/Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-go/deploy/db/neo4j-init.cypher

要求包含以下内容：

1. 创建约束（4 个）：
   - Subject 节点的 id UNIQUE
   - Account 节点的 id UNIQUE
   - Event 节点的 id UNIQUE
   - Case 节点的 id UNIQUE

2. 创建索引（3 个）：
   - (tenant_id, case_id) 复合索引用于 Subject/Account/Event

3. 示例数据（对应 case-demo-2）：
   
   a. 节点：
      - Case: {id: "case-demo-2", tenant_id: "bank-hk-01", state: "investigating"}
      - Subject: {id: "subj-张伟", kind: "person", display_name: "张伟", name_lang: "zh", case_id: "case-demo-2", tenant_id: "bank-hk-01"}
      - Account (3个): 
        * acct-6222-1234: display_name "622****1234", bank "BOCHK", currency "HKD"
        * acct-8888-5678: display_name "888****5678", bank "BOCHK", currency "HKD"
        * acct-9999-0000: display_name "999****0000", bank "SCB", currency "USD"
      - Event (2个):
        * txn-001: kind "transaction", display_name "转账 HKD 50,000", amount 50000.00, currency "HKD"
        * txn-002: kind "transaction", display_name "转账 USD 6,500", amount 6500.00, currency "USD"
   
   b. 关系：
      - (subj-张伟)-[:OWNS {source: "kyc", confidence: 1.0}]->(acct-6222-1234)
      - (acct-6222-1234)-[:TRANSACTED {txn_id: "txn-001", amount: 50000.00, currency: "HKD", occurred_at: datetime("2026-03-15T10:22:00Z")}]->(acct-8888-5678)
      - (acct-8888-5678)-[:TRANSACTED {txn_id: "txn-002", amount: 6500.00, currency: "USD", occurred_at: datetime("2026-03-15T14:30:00Z")}]->(acct-9999-0000)
      - (subj-张伟)-[:BELONGS_TO]->(case-demo-2)
      - (acct-6222-1234)-[:BELONGS_TO]->(case-demo-2)
      - (acct-8888-5678)-[:BELONGS_TO]->(case-demo-2)
      - (acct-9999-0000)-[:BELONGS_TO]->(case-demo-2)

请使用 CREATE CONSTRAINT / CREATE INDEX / CREATE 语句。
所有时间戳使用 datetime() 函数。
```

### 验证步骤（人工执行）
```bash
# 等阶段 5 启动 Neo4j 后验证
```

**DoD（完成标准）**：
- ✅ `neo4j-init.cypher` 文件存在
- ✅ 包含约束、索引和示例数据
- ✅ Cypher 语法正确（可用 Neo4j Desktop 验证）

---

## ✅ 阶段 5：生成验证脚本并启动（40 分钟）

### 提示词给 Grok（5.1 验证脚本）

```
请生成数据库验证脚本。

保存路径：/Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-go/scripts/verify-db.sh

要求：
1. 设置 bash 严格模式（set -euo pipefail）
2. 检查 4 个容器的健康状态（docker ps）
3. 验证 PostgreSQL：
   - 连接测试
   - 列出所有表（\dt）
   - 统计每个表的记录数
   - 验证 tenants 有 2 条、cases 有 3 条
4. 验证 Neo4j：
   - 统计节点总数（MATCH (n) RETURN count(n)）
   - 统计关系总数（MATCH ()-[r]->() RETURN count(r)）
   - 查询 case-demo-2 的子图（MATCH (n {case_id: "case-demo-2"}) RETURN count(n)）
5. 验证 Redis：
   - PING 测试
   - INFO memory
6. 验证 Redpanda：
   - rpk cluster health
   - rpk topic list

返回格式：
✅ 通过 或 ❌ 失败 + 原因

请生成完整的 bash 脚本，包含颜色输出（绿色 ✅、红色 ❌）。
```

### 提示词给 Grok（5.2 启动与验证）

```
现在按以下顺序执行：

1. 启动所有容器：
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-go/deploy
docker-compose up -d

2. 等待容器健康（30 秒）：
sleep 30

3. 执行验证脚本：
chmod +x ../scripts/verify-db.sh
../scripts/verify-db.sh

4. 如果 Neo4j 初始化脚本未自动执行，手动运行：
docker exec -i b221-neo4j cypher-shell -u neo4j -p dev-password < db/neo4j-init.cypher

5. 再次运行验证脚本确认。

请执行上述步骤并报告每一步的结果。
```

### 人工检查清单

```bash
# 1. 容器状态
docker-compose ps
# 期望：4 个容器全部 healthy

# 2. PostgreSQL 表
docker exec -it b221-postgres psql -U b221 -c "\dt"
# 期望：8 张表

docker exec -it b221-postgres psql -U b221 -c "SELECT case_id, state FROM cases;"
# 期望：3 行数据

# 3. Neo4j Browser
open http://localhost:7474
# 登录：neo4j / dev-password
# 执行：MATCH (n) RETURN n LIMIT 25;
# 期望：看到 case-demo-2 的图

# 4. Redis
docker exec -it b221-redis redis-cli PING
# 期望：PONG

# 5. Redpanda
docker exec -it b221-redpanda rpk cluster health
# 期望：Healthy
```

**DoD（完成标准）**：
- ✅ `verify-db.sh` 脚本存在且可执行
- ✅ 4 个容器全部 healthy
- ✅ PostgreSQL 有 8 张表 + 种子数据
- ✅ Neo4j Browser 能看到 case-demo-2 子图
- ✅ Redis PING 返回 PONG
- ✅ Redpanda cluster health 返回 Healthy

---

## 🔧 常见问题与解决方案

### 问题 1：端口冲突

**症状**：
```
Error starting userland proxy: listen tcp4 0.0.0.0:5432: bind: address already in use
```

**解决**：
```bash
# 查看占用端口的进程
lsof -i :5432

# 停止本地 PostgreSQL
brew services stop postgresql

# 或修改 docker-compose.yaml 使用其他端口
ports:
  - "15432:5432"
```

### 问题 2：Neo4j 初始化脚本未执行

**症状**：
```
MATCH (n) RETURN count(n)  # 返回 0
```

**解决**：
```bash
# 手动执行
docker exec -i b221-neo4j cypher-shell -u neo4j -p dev-password \
  < deploy/db/neo4j-init.cypher

# 或进入容器执行
docker exec -it b221-neo4j bash
cypher-shell -u neo4j -p dev-password
# 然后粘贴 Cypher 语句
```

### 问题 3：PostgreSQL 初始化脚本失败

**症状**：
```
docker logs b221-postgres
# 看到 ERROR: syntax error at or near ...
```

**解决**：
```bash
# 停止并删除容器和数据卷
docker-compose down -v

# 检查 schema.sql 语法
docker run --rm -v $(pwd)/deploy/db:/sql postgres:14 \
  psql -U postgres -d postgres -f /sql/schema.sql --dry-run

# 修正后重新启动
docker-compose up -d
```

### 问题 4：Redpanda 启动失败

**症状**：
```
Error: container failed to start
```

**解决**：
```bash
# Redpanda 需要较多内存，检查 Docker 资源限制
# Docker Desktop -> Preferences -> Resources -> Memory >= 4GB

# 或减少 Redpanda 内存配置
--memory 512M
```

---

## 📊 预期输出

### verify-db.sh 成功输出示例

```
=== 221b 数据库验证 ===

[1/4] 检查容器状态...
✅ b221-postgres   healthy
✅ b221-neo4j      healthy
✅ b221-redis      healthy
✅ b221-redpanda   healthy

[2/4] 验证 PostgreSQL...
✅ 连接成功
✅ 表数量：8
✅ tenants: 2 行
✅ users: 3 行
✅ cases: 3 行
✅ evidence: 2 行

[3/4] 验证 Neo4j...
✅ 连接成功
✅ 节点总数：8
✅ 关系总数：7
✅ case-demo-2 子图：7 节点

[4/4] 验证 Redis & Redpanda...
✅ Redis PING: PONG
✅ Redpanda: Healthy

=== 全部验证通过！===
```

---

## 🎯 下一步（对接到 24 小时方案）

完成数据库搭建后，继续执行 [24小时开发方案.md](24小时开发方案.md) 的阶段 2（Go M3-M5）：

```bash
# 工作目录切换到 Go 项目
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-go

# 配置数据库连接（configs/config.yaml）
data:
  database:
    driver: postgres
    source: postgres://b221:dev-password@localhost:5432/221b?sslmode=disable
  neo4j:
    uri: bolt://localhost:7687
    username: neo4j
    password: dev-password
  redis:
    addr: localhost:6379
    db: 0
  kafka:
    brokers:
      - localhost:9092

# 启动 Go 服务
go run ./cmd/b221 -conf ./configs

# 开始 M3 开发...
```

---

## 📝 总结

### 给 Grok 的执行顺序

1. **阶段 1 提示词** → 生成 `docker-compose.yaml`
2. **阶段 2 提示词** → 生成 `schema.sql`
3. **阶段 3 提示词** → 生成 `seed.sql`
4. **阶段 4 提示词** → 生成 `neo4j-init.cypher`
5. **阶段 5.1 提示词** → 生成 `verify-db.sh`
6. **阶段 5.2 提示词** → 启动容器并验证

### 每个阶段的验证点

| 阶段 | 文件 | 验证命令 | 期望结果 |
|------|------|---------|---------|
| 1 | `docker-compose.yaml` | `docker-compose config` | 无语法错误 |
| 2 | `schema.sql` | `psql --dry-run -f schema.sql` | 无 SQL 错误 |
| 3 | `seed.sql` | `psql --dry-run -f seed.sql` | 无 SQL 错误 |
| 4 | `neo4j-init.cypher` | （启动后验证） | 节点数 > 0 |
| 5 | `verify-db.sh` | `./verify-db.sh` | 全部 ✅ |

### 预计时间

- **Grok 生成时间**：5 个提示词 × 平均 5 分钟 = **25 分钟**
- **人工启动验证**：**15 分钟**
- **问题排查缓冲**：**20 分钟**
- **总计**：**60 分钟**（符合 24 小时方案的阶段 1 预算 2 小时）

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>
