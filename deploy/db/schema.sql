-- ============================================================================
-- 221b 数据库 Schema
-- PostgreSQL 14+
-- ============================================================================

-- 启用必要的扩展
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ============================================================================
-- 辅助函数
-- ============================================================================

-- 更新 updated_at 的触发器函数
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- 生成 ULID
CREATE OR REPLACE FUNCTION generate_ulid()
RETURNS TEXT AS $$
DECLARE
    timestamp_part BIGINT;
    random_part TEXT;
BEGIN
    timestamp_part := FLOOR(EXTRACT(EPOCH FROM now()) * 1000);
    random_part := encode(gen_random_bytes(10), 'base32');
    RETURN timestamp_part::TEXT || random_part;
END;
$$ LANGUAGE plpgsql;

-- ============================================================================
-- 核心表
-- ============================================================================

-- 1. 租户表
CREATE TABLE tenants (
    -- 主键
    tenant_id       TEXT PRIMARY KEY,

    -- 租户信息
    name            TEXT NOT NULL,
    tier            TEXT NOT NULL CHECK (tier IN ('trial', 'standard', 'enterprise')),

    -- 配额
    max_cases       INTEGER,
    max_users       INTEGER,

    -- 配置
    settings        JSONB DEFAULT '{}',

    -- 状态
    status          TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended', 'deleted')),

    -- 时间戳
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at      TIMESTAMPTZ
);

-- 索引
CREATE INDEX idx_tenants_status ON tenants(status);

-- 触发器
CREATE TRIGGER trg_tenants_updated_at
    BEFORE UPDATE ON tenants
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

-- 2. 用户表
CREATE TABLE users (
    -- 主键
    user_id         TEXT PRIMARY KEY,

    -- 租户
    tenant_id       TEXT NOT NULL,

    -- 身份
    email           TEXT NOT NULL,
    name            TEXT NOT NULL,
    roles           TEXT[] NOT NULL,  -- ['analyst', 'mlro', 'admin']

    -- 认证
    password_hash   TEXT,  -- bcrypt
    totp_secret     TEXT,  -- 2FA

    -- 状态
    status          TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended', 'deleted')),

    -- 时间戳
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    last_login_at   TIMESTAMPTZ,

    CONSTRAINT fk_tenant FOREIGN KEY (tenant_id) REFERENCES tenants(tenant_id),
    CONSTRAINT uq_email UNIQUE (tenant_id, email)
);

-- 索引
CREATE INDEX idx_users_tenant ON users(tenant_id, status);
CREATE INDEX idx_users_email ON users(email);

-- 3. 案件表
CREATE TABLE cases (
    -- 主键
    case_id         TEXT PRIMARY KEY,

    -- 租户隔离
    tenant_id       TEXT NOT NULL,

    -- 业务字段
    state           TEXT NOT NULL CHECK (state IN ('pending', 'investigating', 'waiting_human', 'closed_str', 'closed_fp')),
    priority        INTEGER DEFAULT 50,

    -- 时间戳
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    closed_at       TIMESTAMPTZ,

    -- 调查相关
    assigned_to     TEXT,  -- 分析师 uid
    run_id          TEXT,  -- agent 运行 ID (thread_id)
    risk_score      INTEGER CHECK (risk_score >= 0 AND risk_score <= 100),
    risk_suggestion TEXT,  -- agent 写回的风险建议
    report_draft    TEXT,  -- SAR 草稿

    -- 乐观锁
    version         INTEGER NOT NULL DEFAULT 0,

    -- 软删除
    deleted_at      TIMESTAMPTZ,

    CONSTRAINT fk_tenant FOREIGN KEY (tenant_id) REFERENCES tenants(tenant_id)
);

-- 索引
CREATE INDEX idx_cases_tenant_state ON cases(tenant_id, state) WHERE deleted_at IS NULL;
CREATE INDEX idx_cases_created_at ON cases(created_at DESC);
CREATE INDEX idx_cases_assigned ON cases(assigned_to) WHERE state IN ('investigating', 'waiting_human');

-- 触发器
CREATE TRIGGER trg_cases_updated_at
    BEFORE UPDATE ON cases
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

-- Row Level Security
ALTER TABLE cases ENABLE ROW LEVEL SECURITY;

CREATE POLICY tenant_isolation ON cases
    FOR ALL
    USING (tenant_id = current_setting('app.tenant_id', TRUE));

-- 4. 告警去重表
CREATE TABLE alert_dedup (
    -- 联合主键
    tenant_id       TEXT NOT NULL,
    alert_id        TEXT NOT NULL,

    -- 指向案件
    case_id         TEXT NOT NULL,

    -- 时间戳
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),

    PRIMARY KEY (tenant_id, alert_id),
    CONSTRAINT fk_case FOREIGN KEY (case_id) REFERENCES cases(case_id)
);

-- 索引
CREATE INDEX idx_dedup_case ON alert_dedup(case_id);

-- 5. 证据表
CREATE TABLE evidence (
    -- 主键
    evidence_id     TEXT PRIMARY KEY,

    -- 关联案件
    case_id         TEXT NOT NULL,
    tenant_id       TEXT NOT NULL,

    -- 证据来源
    source          TEXT NOT NULL CHECK (source IN ('core', 'screening', 'kyc', 'case_system', 'radix', 'observation')),
    source_id       TEXT,  -- 外部系统的 ID

    -- 证据内容
    kind            TEXT NOT NULL,  -- 'transaction', 'hit', 'document', 'path'
    title           TEXT NOT NULL,
    summary         TEXT,
    details         JSONB,  -- 结构化数据：金额、币种、对手方等

    -- 状态
    status          TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted', 'rejected')),
    reviewed_by     TEXT,
    reviewed_at     TIMESTAMPTZ,

    -- 时间戳
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT fk_case FOREIGN KEY (case_id) REFERENCES cases(case_id),
    CONSTRAINT fk_tenant FOREIGN KEY (tenant_id) REFERENCES tenants(tenant_id)
);

-- 索引
CREATE INDEX idx_evidence_case ON evidence(case_id, created_at DESC);
CREATE INDEX idx_evidence_source ON evidence(source, source_id);
CREATE INDEX idx_evidence_status ON evidence(case_id, status);

-- 6. 审核表
CREATE TABLE reviews (
    -- 主键
    review_id       TEXT PRIMARY KEY,

    -- 关联案件
    case_id         TEXT NOT NULL,
    tenant_id       TEXT NOT NULL,

    -- 审核人
    actor           TEXT NOT NULL,  -- uid
    role            TEXT NOT NULL,  -- 'analyst', 'mlro'

    -- 决策
    decision        TEXT NOT NULL CHECK (decision IN ('approve_str', 'approve_fp', 'reject', 'request_more')),
    comment         TEXT,

    -- 四眼原则
    previous_review_id TEXT,  -- 指向上一次审核

    -- 时间戳
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT fk_case FOREIGN KEY (case_id) REFERENCES cases(case_id),
    CONSTRAINT fk_tenant FOREIGN KEY (tenant_id) REFERENCES tenants(tenant_id),
    CONSTRAINT fk_previous FOREIGN KEY (previous_review_id) REFERENCES reviews(review_id)
);

-- 索引
CREATE INDEX idx_reviews_case ON reviews(case_id, created_at DESC);
CREATE INDEX idx_reviews_actor ON reviews(actor);

-- 四眼原则约束函数
CREATE OR REPLACE FUNCTION check_four_eyes()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.previous_review_id IS NOT NULL THEN
        IF EXISTS (
            SELECT 1 FROM reviews
            WHERE review_id = NEW.previous_review_id
              AND actor = NEW.actor
        ) THEN
            RAISE EXCEPTION 'Four-eyes principle violated: same actor % cannot approve twice', NEW.actor;
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- 触发器
CREATE TRIGGER trg_four_eyes
    BEFORE INSERT ON reviews
    FOR EACH ROW
    EXECUTE FUNCTION check_four_eyes();

-- 7. 调查动作记录表
CREATE TABLE investigation_actions (
    -- 主键
    action_id       TEXT PRIMARY KEY,

    -- 关联案件
    case_id         TEXT NOT NULL,
    tenant_id       TEXT NOT NULL,

    -- 调查问题
    problem_id      TEXT NOT NULL,  -- 对应动作知识图谱的问题节点
    problem_name    TEXT NOT NULL,

    -- 执行的动作
    tool_name       TEXT NOT NULL,  -- 'get_graph', 'search', 'trace_funds'
    tool_params     JSONB,

    -- 结果
    result          TEXT NOT NULL CHECK (result IN ('success', 'failure', 'timeout')),
    output_summary  TEXT,
    evidence_ids    TEXT[],  -- 关联的证据 ID

    -- 是否被采纳
    accepted        BOOLEAN DEFAULT FALSE,
    accepted_by     TEXT,
    accepted_at     TIMESTAMPTZ,

    -- 时间戳
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT fk_case FOREIGN KEY (case_id) REFERENCES cases(case_id)
);

-- 索引
CREATE INDEX idx_actions_case ON investigation_actions(case_id, created_at DESC);
CREATE INDEX idx_actions_problem ON investigation_actions(problem_id, accepted);

-- 8. 审计事件表（分区表）
CREATE TABLE audit_events (
    -- 主键
    event_id        BIGSERIAL,

    -- 关联
    tenant_id       TEXT NOT NULL,
    thread_id       TEXT,  -- case_id 或其他业务 ID

    -- 操作
    actor           TEXT NOT NULL,  -- uid 或 'system'
    action          TEXT NOT NULL,  -- 'create_case', 'append_alert', 'start_investigation', 'submit_review'
    target          TEXT NOT NULL,  -- 'case:{case_id}', 'evidence:{evidence_id}'

    -- 结果
    result          TEXT NOT NULL CHECK (result IN ('success', 'failure', 'denied')),
    reason          TEXT,  -- 失败原因

    -- 上下文
    ip_address      INET,
    user_agent      TEXT,
    request_id      TEXT,

    -- 变更前后（可选）
    before_state    JSONB,
    after_state     JSONB,

    -- 时间戳
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT fk_tenant FOREIGN KEY (tenant_id) REFERENCES tenants(tenant_id),
    PRIMARY KEY (event_id, created_at)
) PARTITION BY RANGE (created_at);

-- 创建当前月份的分区
CREATE TABLE audit_events_2026_11 PARTITION OF audit_events
    FOR VALUES FROM ('2026-11-01') TO ('2026-12-01');

CREATE TABLE audit_events_2026_12 PARTITION OF audit_events
    FOR VALUES FROM ('2026-12-01') TO ('2027-01-01');

-- 索引
CREATE INDEX idx_audit_thread ON audit_events(thread_id, created_at DESC);
CREATE INDEX idx_audit_actor ON audit_events(actor, created_at DESC);
CREATE INDEX idx_audit_created ON audit_events(created_at DESC);

-- Row Level Security (只追加，不允许修改删除)
ALTER TABLE audit_events ENABLE ROW LEVEL SECURITY;

CREATE POLICY audit_append_only ON audit_events
    FOR INSERT
    WITH CHECK (true);

CREATE POLICY audit_no_modify ON audit_events
    FOR UPDATE
    USING (false);

CREATE POLICY audit_no_delete ON audit_events
    FOR DELETE
    USING (false);

-- ============================================================================
-- 完成
-- ============================================================================

-- 输出表统计
SELECT
    schemaname,
    tablename,
    pg_size_pretty(pg_total_relation_size(schemaname||'.'||tablename)) AS size
FROM pg_tables
WHERE schemaname = 'public'
ORDER BY pg_total_relation_size(schemaname||'.'||tablename) DESC;
