# 221b-ai-agent 数据库方案

> **状态**: 📋 规划中，暂不实施  
> **接入时机**: M7 LangGraph完整实现后  
> **目的**: Agent会话管理、知识库、性能分析、训练数据

---

## 设计原则

```
┌──────────────────────────────────────────────────────────┐
│           Agent数据库独立性原则                           │
├──────────────────────────────────────────────────────────┤
│ 1. 物理隔离    与221b-go业务库分离，独立PG实例           │
│ 2. 单向依赖    可读业务库（只读副本），业务库不依赖Agent │
│ 3. 可清理      会话数据可定期删除，不影响业务           │
│ 4. AI优化      针对向量检索、JSONB查询、时序分析优化    │
│ 5. 脱敏        同步的训练数据必须脱敏                   │
└──────────────────────────────────────────────────────────┘
```

---

## 数据库选型

| 组件 | 技术 | 版本 | 用途 |
|------|------|------|------|
| **主库** | PostgreSQL + pgvector | 16+ | 会话、知识库、训练数据 |
| **向量检索** | pgvector / Milvus | - | RAG知识库embedding |
| **缓存** | Redis (可复用221b-go) | 7+ | 会话去重、热点数据 |

**为什么不用Neo4j？**
- Agent的数据结构以文档和时序为主，不是图结构
- PostgreSQL的JSONB + 时序扩展已足够

---

## Schema设计

### 1. LangGraph会话管理

#### checkpoints 表
```sql
CREATE TABLE checkpoints (
    -- 主键
    thread_id       TEXT NOT NULL,              -- = case_id (一案一个会话)
    checkpoint_id   TEXT NOT NULL,
    
    -- 层级关系
    parent_id       TEXT,
    
    -- 会话状态（LangGraph序列化）
    checkpoint      JSONB NOT NULL,             -- {v, id, ts, channel_values}
    metadata        JSONB,                      -- {source, writes, ...}
    
    -- 时间戳
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    
    PRIMARY KEY (thread_id, checkpoint_id)
);

-- 索引
CREATE INDEX idx_checkpoints_thread_time ON checkpoints(thread_id, created_at DESC);
CREATE INDEX idx_checkpoints_parent ON checkpoints(parent_id) WHERE parent_id IS NOT NULL;

-- GIN索引支持JSONB查询
CREATE INDEX idx_checkpoints_metadata ON checkpoints USING GIN (metadata jsonb_path_ops);
```

**示例数据**：
```json
{
  "thread_id": "case-7a1f",
  "checkpoint_id": "1732181234567-0",
  "parent_id": null,
  "checkpoint": {
    "v": 1,
    "ts": "2026-11-21T10:00:34Z",
    "channel_values": {
      "messages": [
        {"role": "human", "content": "调查这个案件"},
        {"role": "assistant", "content": "...", "tool_calls": [...]}
      ],
      "tools": {
        "get_case_brief": {"result": {"case_id": "case-7a1f", ...}},
        "trace_funds": {"result": {"paths": [...]}}
      }
    }
  },
  "metadata": {
    "source": "api",
    "writes": {"agent": {"messages": [...]}}
  }
}
```

#### sessions 表（元数据）
```sql
CREATE TABLE sessions (
    -- 主键
    session_id      TEXT PRIMARY KEY,
    
    -- 关联
    case_id         TEXT NOT NULL,              -- 关联业务库的案件
    thread_id       TEXT NOT NULL,              -- = case_id
    run_id          TEXT NOT NULL,              -- 每次调查的run_id
    
    -- 用户
    analyst_id      TEXT NOT NULL,
    tenant_id       TEXT NOT NULL,
    
    -- 状态
    status          TEXT NOT NULL CHECK (status IN ('running', 'completed', 'failed', 'timeout')),
    
    -- 性能
    token_usage     JSONB,                      -- {prompt: 1234, completion: 567, total: 1801}
    duration_ms     INTEGER,
    
    -- 时间戳
    started_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    ended_at        TIMESTAMPTZ,
    
    CONSTRAINT fk_thread FOREIGN KEY (thread_id) REFERENCES checkpoints(thread_id) ON DELETE CASCADE
);

-- 索引
CREATE INDEX idx_sessions_case ON sessions(case_id, started_at DESC);
CREATE INDEX idx_sessions_analyst ON sessions(analyst_id, started_at DESC);
CREATE INDEX idx_sessions_status ON sessions(status) WHERE status = 'running';
```

---

### 2. 知识库（RAG）

#### documents 表
```sql
CREATE EXTENSION IF NOT EXISTS vector;  -- pgvector扩展

CREATE TABLE documents (
    -- 主键
    doc_id          TEXT PRIMARY KEY,
    
    -- 内容
    title           TEXT NOT NULL,
    content         TEXT NOT NULL,
    doc_type        TEXT NOT NULL,              -- 'aml_regulation', 'case_template', 'typology'
    language        TEXT NOT NULL DEFAULT 'zh',
    
    -- 元数据
    metadata        JSONB,                      -- {source, version, tags, ...}
    
    -- Embedding（文档级别，用于粗筛）
    embedding       vector(1536),               -- OpenAI text-embedding-3-small
    
    -- 状态
    status          TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'archived')),
    
    -- 时间戳
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 索引
CREATE INDEX idx_documents_type ON documents(doc_type, status);
CREATE INDEX idx_documents_metadata ON documents USING GIN (metadata jsonb_path_ops);

-- 向量索引（IVFFlat或HNSW）
CREATE INDEX idx_documents_embedding ON documents 
    USING ivfflat (embedding vector_cosine_ops)
    WITH (lists = 100);  -- 根据数据量调整
```

#### chunks 表（文档分块）
```sql
CREATE TABLE chunks (
    -- 主键
    chunk_id        TEXT PRIMARY KEY,
    
    -- 关联文档
    doc_id          TEXT NOT NULL,
    
    -- 分块内容
    text            TEXT NOT NULL,
    position        INTEGER NOT NULL,           -- 在文档中的位置（第几块）
    
    -- Embedding（块级别，用于精确检索）
    embedding       vector(1536),
    
    -- 时间戳
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    
    CONSTRAINT fk_doc FOREIGN KEY (doc_id) REFERENCES documents(doc_id) ON DELETE CASCADE
);

-- 索引
CREATE INDEX idx_chunks_doc ON chunks(doc_id, position);

-- 向量索引
CREATE INDEX idx_chunks_embedding ON chunks 
    USING ivfflat (embedding vector_cosine_ops)
    WITH (lists = 500);  -- 分块数量更多，lists更大
```

**向量检索示例**：
```sql
-- 检索最相关的5个chunks
SELECT 
    c.chunk_id,
    c.text,
    d.title,
    d.doc_type,
    1 - (c.embedding <=> $1::vector) AS similarity
FROM chunks c
JOIN documents d ON c.doc_id = d.doc_id
WHERE d.status = 'active'
  AND d.doc_type = ANY($2)  -- ['aml_regulation', 'typology']
ORDER BY c.embedding <=> $1::vector
LIMIT 5;
```

---

### 3. 工具调用追踪

#### tool_calls 表
```sql
CREATE TABLE tool_calls (
    -- 主键
    call_id         TEXT PRIMARY KEY,
    
    -- 关联
    session_id      TEXT NOT NULL,
    case_id         TEXT NOT NULL,
    
    -- 工具信息
    tool_name       TEXT NOT NULL,              -- 'get_case_brief', 'trace_funds', ...
    input_params    JSONB NOT NULL,
    output_result   JSONB,
    
    -- 性能
    duration_ms     INTEGER,
    success         BOOLEAN NOT NULL,
    error_message   TEXT,
    
    -- 时间戳
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    
    CONSTRAINT fk_session FOREIGN KEY (session_id) REFERENCES sessions(session_id) ON DELETE CASCADE
);

-- 索引
CREATE INDEX idx_tool_calls_session ON tool_calls(session_id, created_at);
CREATE INDEX idx_tool_calls_tool ON tool_calls(tool_name, success, created_at DESC);
CREATE INDEX idx_tool_calls_performance ON tool_calls(tool_name, duration_ms DESC);
```

**性能分析查询**：
```sql
-- 各工具平均耗时和成功率
SELECT 
    tool_name,
    COUNT(*) AS total_calls,
    AVG(duration_ms) AS avg_duration_ms,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY duration_ms) AS p50,
    PERCENTILE_CONT(0.95) WITHIN GROUP (ORDER BY duration_ms) AS p95,
    SUM(CASE WHEN success THEN 1 ELSE 0 END)::FLOAT / COUNT(*) AS success_rate
FROM tool_calls
WHERE created_at > NOW() - INTERVAL '7 days'
GROUP BY tool_name
ORDER BY total_calls DESC;
```

---

### 4. 人工反馈

#### feedback 表
```sql
CREATE TABLE feedback (
    -- 主键
    feedback_id     TEXT PRIMARY KEY,
    
    -- 关联
    session_id      TEXT NOT NULL,
    case_id         TEXT NOT NULL,
    analyst_id      TEXT NOT NULL,
    
    -- 评分
    rating          INTEGER CHECK (rating BETWEEN 1 AND 5),
    helpful         BOOLEAN,
    accurate        BOOLEAN,
    
    -- 详细反馈
    comments        TEXT,
    issue_type      TEXT,                       -- 'hallucination', 'missing_evidence', 'wrong_conclusion'
    
    -- 时间戳
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    
    CONSTRAINT fk_session FOREIGN KEY (session_id) REFERENCES sessions(session_id) ON DELETE CASCADE
);

-- 索引
CREATE INDEX idx_feedback_session ON feedback(session_id);
CREATE INDEX idx_feedback_analyst ON feedback(analyst_id, created_at DESC);
CREATE INDEX idx_feedback_rating ON feedback(rating, created_at DESC);
```

---

### 5. 训练数据

#### trajectories 表
```sql
CREATE TABLE trajectories (
    -- 主键
    trajectory_id   TEXT PRIMARY KEY,
    
    -- 关联（脱敏后的case_id）
    case_id_hash    TEXT NOT NULL,              -- SHA256(case_id + salt)
    tenant_id       TEXT NOT NULL,
    
    -- 轨迹数据
    steps           JSONB[] NOT NULL,           -- [{state, action, observation, reward}]
    final_outcome   TEXT NOT NULL CHECK (final_outcome IN ('STR', 'FP')),
    
    -- 质量评分
    quality_score   FLOAT CHECK (quality_score BETWEEN 0 AND 1),
    feedback_rating FLOAT,                      -- 来自feedback表的平均分
    
    -- 统计
    total_steps     INTEGER NOT NULL,
    duration_minutes INTEGER,
    tools_used      TEXT[],
    
    -- 时间戳
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    synced_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 索引
CREATE INDEX idx_trajectories_outcome ON trajectories(final_outcome, quality_score DESC);
CREATE INDEX idx_trajectories_quality ON trajectories(quality_score DESC) WHERE quality_score >= 0.8;
CREATE INDEX idx_trajectories_tenant ON trajectories(tenant_id, created_at DESC);
CREATE INDEX idx_trajectories_tools ON trajectories USING GIN (tools_used);
```

**示例数据**：
```json
{
  "trajectory_id": "traj-abc123",
  "case_id_hash": "8f3d2e1a...",  // 脱敏
  "tenant_id": "bank-hk-01",
  "steps": [
    {"state": "NEW", "action": "start_investigation", "reward": 0},
    {"state": "INVESTIGATING", "action": "get_case_brief", "observation": {...}, "reward": 0.1},
    {"state": "INVESTIGATING", "action": "trace_funds", "observation": {...}, "reward": 0.3},
    {"state": "INVESTIGATING", "action": "radix_search", "observation": {...}, "reward": 0.2},
    {"state": "INVESTIGATING", "action": "propose_finding", "observation": {...}, "reward": 0.8},
    {"state": "PENDING_REVIEW", "action": "submit_review", "reward": 1.0}
  ],
  "final_outcome": "STR",
  "quality_score": 0.92,
  "feedback_rating": 4.5,
  "total_steps": 6,
  "duration_minutes": 12,
  "tools_used": ["get_case_brief", "trace_funds", "radix_search", "propose_finding"]
}
```

---

## 数据同步策略

### 从业务库同步到Agent库

```sql
-- 同步脚本（Python/SQL）
-- 每天凌晨2点执行

-- 1. 同步已结案件的轨迹（脱敏）
INSERT INTO agent_db.trajectories (
    trajectory_id,
    case_id_hash,
    tenant_id,
    steps,
    final_outcome,
    quality_score,
    total_steps,
    duration_minutes,
    tools_used,
    synced_at
)
SELECT 
    'traj-' || encode(sha256(c.case_id::bytea), 'hex'),
    encode(sha256((c.case_id || 'salt-2026')::bytea), 'hex'),
    c.tenant_id,
    array_agg(
        jsonb_build_object(
            'state', COALESCE(LAG(ev.payload->>'to') OVER w, 'NEW'),
            'action', ev.type,
            'observation', CASE 
                WHEN ev.type = 'agent.tool_called' THEN ev.payload->'output_summary'
                ELSE NULL
            END,
            'reward', calculate_reward(ev.type, ev.result)
        ) ORDER BY ev.created_at
    ) AS steps,
    CASE WHEN c.state = 'CLOSED_STR' THEN 'STR' ELSE 'FP' END,
    calculate_quality_score(c.finding, c.evidence),
    COUNT(ev.event_id),
    EXTRACT(EPOCH FROM (MAX(ev.created_at) - MIN(ev.created_at))) / 60,
    array_agg(DISTINCT ev.payload->>'tool' ORDER BY ev.payload->>'tool') 
        FILTER (WHERE ev.type = 'agent.tool_called'),
    NOW()
FROM business_db.cases c
JOIN business_db.case_events ev ON c.case_id = ev.case_id
WHERE c.state IN ('CLOSED_STR', 'CLOSED_FP')
  AND c.updated_at > NOW() - INTERVAL '1 day'
  AND ev.type LIKE 'agent.%'
GROUP BY c.case_id, c.tenant_id, c.state, c.finding, c.evidence
WINDOW w AS (PARTITION BY c.case_id ORDER BY ev.created_at)
ON CONFLICT (case_id_hash) DO UPDATE SET
    steps = EXCLUDED.steps,
    quality_score = EXCLUDED.quality_score,
    synced_at = NOW();
```

### 脱敏规则

| 字段 | 脱敏方法 |
|------|---------|
| `case_id` | SHA256(case_id + salt) → case_id_hash |
| 人名 | 替换为占位符 `[PERSON_A]`, `[PERSON_B]` |
| 账号 | 保留前4后4位，中间 `****` |
| 金额 | 保留数量级，随机化个位 |
| 地址 | 只保留城市级别 |

---

## 性能优化

### 1. 分区策略

```sql
-- sessions 表按月分区
CREATE TABLE sessions_2026_11 PARTITION OF sessions
    FOR VALUES FROM ('2026-11-01') TO ('2026-12-01');

CREATE TABLE sessions_2026_12 PARTITION OF sessions
    FOR VALUES FROM ('2026-12-01') TO ('2027-01-01');

-- 自动清理旧分区（保留3个月）
DROP TABLE IF EXISTS sessions_2026_08;
```

### 2. 向量索引优化

```sql
-- 根据数据量选择索引类型

-- 小规模 (< 100万): IVFFlat
CREATE INDEX idx_chunks_embedding ON chunks 
    USING ivfflat (embedding vector_cosine_ops)
    WITH (lists = 500);

-- 大规模 (> 100万): HNSW (更快，但构建慢)
CREATE INDEX idx_chunks_embedding ON chunks 
    USING hnsw (embedding vector_cosine_ops)
    WITH (m = 16, ef_construction = 64);
```

### 3. 连接池配置

```python
# Agent数据库连接池
from psycopg_pool import ConnectionPool

agent_db_pool = ConnectionPool(
    conninfo="postgresql://agent:password@agent-postgres:5432/agent_db",
    min_size=5,
    max_size=20,
    timeout=10,
    max_idle=300  # 5分钟
)
```

---

## 监控与维护

### 关键指标

```sql
-- 1. 会话数量与时长
SELECT 
    DATE_TRUNC('day', started_at) AS date,
    COUNT(*) AS total_sessions,
    AVG(duration_ms) / 1000 AS avg_duration_sec,
    SUM(CASE WHEN status = 'completed' THEN 1 ELSE 0 END)::FLOAT / COUNT(*) AS completion_rate
FROM sessions
WHERE started_at > NOW() - INTERVAL '7 days'
GROUP BY date
ORDER BY date;

-- 2. 知识库使用率
SELECT 
    d.doc_type,
    COUNT(DISTINCT c.chunk_id) AS chunks_retrieved,
    COUNT(*) AS total_retrievals
FROM tool_calls tc
JOIN LATERAL (
    SELECT chunk_id FROM chunks 
    WHERE chunk_id = ANY(tc.output_result->'chunk_ids')
) c ON true
JOIN chunks ch ON c.chunk_id = ch.chunk_id
JOIN documents d ON ch.doc_id = d.doc_id
WHERE tc.tool_name = 'retrieve_knowledge'
  AND tc.created_at > NOW() - INTERVAL '7 days'
GROUP BY d.doc_type;

-- 3. 训练数据质量分布
SELECT 
    final_outcome,
    FLOOR(quality_score * 10) / 10 AS quality_bucket,
    COUNT(*) AS count
FROM trajectories
GROUP BY final_outcome, quality_bucket
ORDER BY final_outcome, quality_bucket DESC;
```

### 定期维护

```sql
-- 清理过期会话（保留90天）
DELETE FROM sessions 
WHERE ended_at < NOW() - INTERVAL '90 days'
  AND status != 'running';

-- VACUUM分析
VACUUM ANALYZE checkpoints;
VACUUM ANALYZE tool_calls;

-- 重建向量索引（每月）
REINDEX INDEX CONCURRENTLY idx_chunks_embedding;
```

---

## 迁移路径

### Phase 1: Checkpointer迁移 (M7)

```python
# 从内存切换到PostgreSQL
- checkpointer = MemorySaver()
+ checkpointer = PostgresSaver(conn_string=agent_db_conn)
```

**影响**：
- ✅ 会话持久化，Agent重启不丢失
- ✅ 多实例Agent共享会话
- ⚠️ 需要初始化checkpoints表

### Phase 2: 工具调用追踪 (M7+)

```python
# 在mcphandler里埋点
from agent_db import log_tool_call

@mcp.tool("trace_funds")
def trace_funds(case_id, from_account, ...):
    start = time.time()
    try:
        result = observation_uc.TraceFunds(...)
        log_tool_call(
            session_id=ctx.session_id,
            tool_name="trace_funds",
            input_params={"case_id": case_id, ...},
            output_result=result,
            duration_ms=(time.time() - start) * 1000,
            success=True
        )
        return result
    except Exception as e:
        log_tool_call(..., success=False, error_message=str(e))
        raise
```

### Phase 3: 知识库接入 (M8)

```python
# 增加RAG工具
@mcp.tool("retrieve_knowledge")
def retrieve_knowledge(query: str, doc_types: list[str], top_k=5):
    embedding = openai.Embedding.create(input=query)
    
    # 查询Agent数据库
    chunks = agent_db.execute("""
        SELECT c.text, d.title, d.doc_type
        FROM chunks c
        JOIN documents d ON c.doc_id = d.doc_id
        WHERE d.doc_type = ANY($1)
          AND d.status = 'active'
        ORDER BY c.embedding <=> $2::vector
        LIMIT $3
    """, (doc_types, embedding, top_k))
    
    return chunks
```

### Phase 4: 训练数据同步 (M9)

```bash
# Cron任务
0 2 * * * python sync_trajectories.py
```

---

## 成本估算

### 存储

| 数据类型 | 单条大小 | 增长率 | 1年存储 |
|---------|---------|--------|---------|
| checkpoints | ~10KB | 每案件2-5条 | 10万案件 × 3条 × 10KB = 3GB |
| sessions | ~500B | 每案件1条 | 10万 × 500B = 50MB |
| tool_calls | ~2KB | 每案件20条 | 10万 × 20条 × 2KB = 4GB |
| chunks | ~1KB + 6KB(embedding) | 1万文档 × 100块 | 100万 × 7KB = 7GB |
| trajectories | ~50KB | 每案件1条（脱敏） | 10万 × 50KB = 5GB |

**总计**: ~20GB/年（未压缩）

### 计算

- PostgreSQL实例: 4核8GB (约$100/月)
- 向量检索QPS: ~100 (pgvector足够，无需Milvus)

---

## 安全考虑

### 1. 访问控制

```sql
-- Agent专用用户，只能访问agent_db
CREATE USER agent_app WITH PASSWORD 'secure_password';
GRANT CONNECT ON DATABASE agent_db TO agent_app;
GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA public TO agent_app;

-- 禁止访问业务库
REVOKE CONNECT ON DATABASE 221b FROM agent_app;
```

### 2. 脱敏验证

```sql
-- 检查trajectories表是否泄露原始case_id
SELECT 
    trajectory_id,
    case_id_hash,
    LENGTH(case_id_hash) AS hash_length,
    CASE 
        WHEN case_id_hash LIKE 'case-%' THEN 'LEAKED'
        ELSE 'OK'
    END AS status
FROM trajectories
WHERE case_id_hash LIKE 'case-%';
-- 应该返回0行
```

---

## 总结

### Agent数据库vs业务数据库

| 维度 | 业务数据库 (221b-go) | Agent数据库 (221b-ai-agent) |
|------|---------------------|---------------------------|
| **用途** | 案件管理、证据存储、审计 | 会话管理、知识库、训练数据 |
| **访问方式** | Go后端直连 | Python Agent直连 |
| **数据敏感度** | 高（包含原始数据） | 中（脱敏后数据） |
| **一致性** | 强一致性（ACID） | 最终一致性 |
| **保留期** | 永久（合规要求） | 90天会话 + 永久训练数据 |
| **实施时间** | M0-M6 | M7+ |

### 接入时机

- ✅ **M7**: Checkpointer迁移到PG
- 🔄 **M8**: 知识库RAG接入
- 🔄 **M9**: 训练数据同步
- 🔄 **M10**: 强化学习训练

---

**参考文档**：
- [221b/数据库方案.md](../../221b/数据库方案.md) - 业务数据库设计
- [221b-explore/README.md](../README.md) - 架构总览
- [opus-5.5-complete.md](../221b-go/opus-5.5-complete.md) - M0-M6实施计划

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
