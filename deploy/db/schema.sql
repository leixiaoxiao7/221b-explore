-- ============================================================================
-- 221b Business Database Schema v2.1
-- PostgreSQL 14+
-- Go 独占写入。当前 221b-go 进程仍用内存，不连接本库。
-- 表定义对齐 数据库方案_v2.md；字段来源见 数据库方案_v2.1_数据来源标注版.md。
-- ============================================================================

CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- ============================================================================
-- 1. 权限与身份
-- ============================================================================

CREATE TABLE roles (
    id SERIAL PRIMARY KEY,
    role_name TEXT NOT NULL UNIQUE,  -- analyst, mlro, external_client
    description TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE roles IS '系统角色定义';

CREATE TABLE tenants (
    tenant_id TEXT PRIMARY KEY,  -- bank-hk-01, bank-th-01
    name TEXT NOT NULL,
    tier TEXT NOT NULL CHECK (tier IN ('trial', 'standard', 'enterprise')),
    max_cases INTEGER,
    max_users INTEGER,
    settings JSONB DEFAULT '{}',
    status TEXT NOT NULL DEFAULT 'active'
           CHECK (status IN ('active', 'suspended', 'deleted')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_tenants_status ON tenants(status);

CREATE TRIGGER trg_tenants_updated_at
    BEFORE UPDATE ON tenants
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

COMMENT ON TABLE tenants IS '租户表';

CREATE TABLE users (
    id SERIAL PRIMARY KEY,
    username TEXT NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    user_kind TEXT NOT NULL CHECK (user_kind IN ('staff', 'external')),
    tenant_id TEXT NOT NULL REFERENCES tenants(tenant_id),
    role_id INTEGER NOT NULL REFERENCES roles(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_login_at TIMESTAMPTZ,
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE INDEX idx_users_tenant ON users(tenant_id);
CREATE INDEX idx_users_role ON users(role_id);

COMMENT ON TABLE users IS '用户表。staff 为内部员工，external 为银行外部用户';

CREATE TABLE role_tool_permission (
    id SERIAL PRIMARY KEY,
    role_id INTEGER NOT NULL REFERENCES roles(id),
    tool_name TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (role_id, tool_name)
);

COMMENT ON TABLE role_tool_permission IS '角色与 MCP 工具权限映射，由 Go 配置';

-- ============================================================================
-- 2. 案件
-- ============================================================================

CREATE TABLE cases (
    case_id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(tenant_id),
    state TEXT NOT NULL DEFAULT 'pending'
          CHECK (state IN ('pending', 'running', 'waiting_human', 'done')),
    priority INTEGER DEFAULT 50 CHECK (priority >= 0 AND priority <= 100),
    assigned_to TEXT,
    risk_suggestion TEXT,
    report_draft TEXT,
    external_case_ref TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    closed_at TIMESTAMPTZ,
    version INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX idx_cases_tenant_state ON cases(tenant_id, state);
CREATE INDEX idx_cases_created_at ON cases(created_at DESC);
CREATE INDEX idx_cases_assigned ON cases(assigned_to)
    WHERE state IN ('running', 'waiting_human');

CREATE TRIGGER trg_cases_updated_at
    BEFORE UPDATE ON cases
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

ALTER TABLE cases ENABLE ROW LEVEL SECURITY;

-- app.cross_tenant=1 仅 supervisor 角色由 Go 设置，放行跨租户只读
CREATE POLICY tenant_isolation ON cases
    FOR ALL
    USING (tenant_id = current_setting('app.tenant_id', TRUE)
           OR current_setting('app.cross_tenant', TRUE) = '1')
    WITH CHECK (tenant_id = current_setting('app.tenant_id', TRUE));

COMMENT ON TABLE cases IS '案件卷宗。state 由 Go 控制';
COMMENT ON COLUMN cases.state IS 'pending: 立案; running: 调查中; waiting_human: 草稿已写回; done: 已结案';
COMMENT ON COLUMN cases.risk_suggestion IS 'Agent 通过 MCP UpdateCaseDraft 写入，必须引用 evidence_id';
COMMENT ON COLUMN cases.report_draft IS 'Agent 通过 MCP UpdateCaseDraft 写入，必须引用 evidence_id 或 order_id';
COMMENT ON COLUMN cases.assigned_to IS '规则自动分配或人工改派，值为 users.username';

CREATE TABLE alerts (
    alert_id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(tenant_id),
    source TEXT NOT NULL
           CHECK (source IN ('core', 'screening', 'kyc', 'case_system', 'payment_message')),
    severity TEXT,
    occurred_at TIMESTAMPTZ NOT NULL,
    received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    case_id TEXT NOT NULL REFERENCES cases(case_id),
    raw JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_alerts_case ON alerts(case_id);
CREATE INDEX idx_alerts_tenant_occurred ON alerts(tenant_id, occurred_at DESC);
CREATE INDEX idx_alerts_source ON alerts(source);

ALTER TABLE alerts ENABLE ROW LEVEL SECURITY;

CREATE POLICY tenant_isolation ON alerts
    FOR ALL
    USING (tenant_id = current_setting('app.tenant_id', TRUE)
           OR current_setting('app.cross_tenant', TRUE) = '1')
    WITH CHECK (tenant_id = current_setting('app.tenant_id', TRUE));

COMMENT ON TABLE alerts IS '告警原文。alert_id 是幂等键';

CREATE TABLE orders (
    order_id TEXT PRIMARY KEY,
    case_id TEXT NOT NULL REFERENCES cases(case_id),
    tenant_id TEXT NOT NULL REFERENCES tenants(tenant_id),
    account_no TEXT NOT NULL,
    counterparty_no TEXT,
    amount NUMERIC(20, 2) NOT NULL,
    currency TEXT NOT NULL,
    direction TEXT NOT NULL CHECK (direction IN ('credit', 'debit')),
    booked_at TIMESTAMPTZ NOT NULL,
    data_source TEXT NOT NULL
                CHECK (data_source IN ('alert_embedded', 'bank_adapter_pull', 'manual_import')),
    raw JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_orders_case ON orders(case_id);
CREATE INDEX idx_orders_account ON orders(account_no);
CREATE INDEX idx_orders_counterparty ON orders(counterparty_no);
CREATE INDEX idx_orders_booked_at ON orders(booked_at DESC);

ALTER TABLE orders ENABLE ROW LEVEL SECURITY;

CREATE POLICY tenant_isolation ON orders
    FOR ALL
    USING (tenant_id = current_setting('app.tenant_id', TRUE)
           OR current_setting('app.cross_tenant', TRUE) = '1')
    WITH CHECK (tenant_id = current_setting('app.tenant_id', TRUE));

COMMENT ON TABLE orders IS '交易流水';
COMMENT ON COLUMN orders.data_source IS 'alert_embedded: Alert 自带; bank_adapter_pull: 后补拉取; manual_import: 人工导入';

-- ============================================================================
-- 3. 证据
-- ============================================================================

CREATE TABLE evidences (
    id SERIAL PRIMARY KEY,
    evidence_id TEXT NOT NULL UNIQUE,
    case_id TEXT NOT NULL REFERENCES cases(case_id),
    tenant_id TEXT NOT NULL REFERENCES tenants(tenant_id),
    source TEXT NOT NULL
           CHECK (source IN (
               'alert_import',
               'bank_kyc_adapter',
               'bank_account_adapter',
               'bank_txn_adapter',
               'radix_search',
               'manual_upload',
               'ai_suggestion'
           )),
    source_id TEXT,
    source_system TEXT,
    content JSONB NOT NULL,
    review_status TEXT NOT NULL DEFAULT 'pending'
                  CHECK (review_status IN ('pending', 'confirmed', 'rejected')),
    reviewed_by TEXT,
    reviewed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_evidences_case ON evidences(case_id);
CREATE INDEX idx_evidences_source ON evidences(source);
CREATE INDEX idx_evidences_source_id ON evidences(source_id);
CREATE INDEX idx_evidences_review_status ON evidences(case_id, review_status);

ALTER TABLE evidences ENABLE ROW LEVEL SECURITY;

CREATE POLICY tenant_isolation ON evidences
    FOR ALL
    USING (tenant_id = current_setting('app.tenant_id', TRUE)
           OR current_setting('app.cross_tenant', TRUE) = '1')
    WITH CHECK (tenant_id = current_setting('app.tenant_id', TRUE));

COMMENT ON TABLE evidences IS '万能证据表。外部查询快照与人工上传都落在这里';
COMMENT ON COLUMN evidences.evidence_id IS '供 Agent 引用，形如 ev-{ulid}';
COMMENT ON COLUMN evidences.source IS 'alert_import / bank_*_adapter / radix_search 由 Go 写入; manual_upload 由人工上传; ai_suggestion 由 Agent 生成且需人工确认';
COMMENT ON COLUMN evidences.review_status IS 'pending 由系统设置; confirmed / rejected 由人工操作';

-- ============================================================================
-- 4. 证据图（Demo 用 PG 投影）
-- ============================================================================

CREATE TABLE graph_nodes (
    id SERIAL PRIMARY KEY,
    node_id TEXT NOT NULL UNIQUE,
    case_id TEXT NOT NULL REFERENCES cases(case_id),
    tenant_id TEXT NOT NULL REFERENCES tenants(tenant_id),
    kind TEXT NOT NULL
         CHECK (kind IN ('subject', 'account', 'event', 'device')),
    display_name TEXT NOT NULL,
    props JSONB DEFAULT '{}',
    derived_from_evidence_id TEXT,
    derived_from_order_id TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_graph_nodes_case ON graph_nodes(case_id);
CREATE INDEX idx_graph_nodes_kind ON graph_nodes(kind);
CREATE INDEX idx_graph_nodes_display_name ON graph_nodes(display_name);

ALTER TABLE graph_nodes ENABLE ROW LEVEL SECURITY;

CREATE POLICY tenant_isolation ON graph_nodes
    FOR ALL
    USING (tenant_id = current_setting('app.tenant_id', TRUE)
           OR current_setting('app.cross_tenant', TRUE) = '1')
    WITH CHECK (tenant_id = current_setting('app.tenant_id', TRUE));

COMMENT ON TABLE graph_nodes IS '证据图节点。Demo 存在 PG；生产可替换为 Neo4j';
COMMENT ON COLUMN graph_nodes.display_name IS '初始值从 Alert 或 orders 提取；归并后由 AI 建议、人工确认、Go 执行修改';

CREATE TABLE graph_edges (
    id SERIAL PRIMARY KEY,
    edge_id TEXT NOT NULL UNIQUE,
    case_id TEXT NOT NULL REFERENCES cases(case_id),
    tenant_id TEXT NOT NULL REFERENCES tenants(tenant_id),
    from_node_id TEXT NOT NULL REFERENCES graph_nodes(node_id),
    to_node_id TEXT NOT NULL REFERENCES graph_nodes(node_id),
    kind TEXT NOT NULL
         CHECK (kind IN ('owns', 'transacted', 'same_device', 'same_name', 'layer')),
    props JSONB DEFAULT '{}',
    derived_from_order_id TEXT,
    derived_from_evidence_id TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_graph_edges_case ON graph_edges(case_id);
CREATE INDEX idx_graph_edges_from ON graph_edges(from_node_id);
CREATE INDEX idx_graph_edges_to ON graph_edges(to_node_id);
CREATE INDEX idx_graph_edges_kind ON graph_edges(kind);

ALTER TABLE graph_edges ENABLE ROW LEVEL SECURITY;

CREATE POLICY tenant_isolation ON graph_edges
    FOR ALL
    USING (tenant_id = current_setting('app.tenant_id', TRUE)
           OR current_setting('app.cross_tenant', TRUE) = '1')
    WITH CHECK (tenant_id = current_setting('app.tenant_id', TRUE));

COMMENT ON TABLE graph_edges IS '证据图边';
COMMENT ON COLUMN graph_edges.kind IS 'owns / transacted / same_device / same_name / layer。same_name 是归并前候选，确认后删除';
COMMENT ON COLUMN graph_edges.props IS 'transacted 边包含 amount、currency、booked_at';

-- ============================================================================
-- 5. 审计
-- ============================================================================

CREATE TABLE audit_events (
    id BIGSERIAL PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(tenant_id),
    case_id TEXT,
    operator_user_id INTEGER REFERENCES users(id),
    operator_kind TEXT NOT NULL CHECK (operator_kind IN ('human', 'agent', 'system')),
    action TEXT NOT NULL,
    target_type TEXT,
    target_id TEXT,
    result TEXT NOT NULL CHECK (result IN ('success', 'failure', 'denied')),
    error_message TEXT,
    request_id TEXT,
    ip_address INET,
    user_agent TEXT,
    before_state JSONB,
    after_state JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_audit_events_case ON audit_events(case_id, created_at DESC);
CREATE INDEX idx_audit_events_operator ON audit_events(operator_user_id, created_at DESC);
CREATE INDEX idx_audit_events_action ON audit_events(action);
CREATE INDEX idx_audit_events_created_at ON audit_events(created_at DESC);

ALTER TABLE audit_events ENABLE ROW LEVEL SECURITY;

CREATE POLICY audit_tenant_read ON audit_events
    FOR SELECT
    USING (tenant_id = current_setting('app.tenant_id', TRUE)
           OR current_setting('app.cross_tenant', TRUE) = '1');

CREATE POLICY audit_append_only ON audit_events
    FOR INSERT
    WITH CHECK (true);

CREATE POLICY audit_no_modify ON audit_events
    FOR UPDATE
    USING (false);

CREATE POLICY audit_no_delete ON audit_events
    FOR DELETE
    USING (false);

-- 表主和超级用户会绕过 RLS。触发器对所有角色禁止改、删。
CREATE OR REPLACE FUNCTION reject_audit_mutation()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'audit_events is append-only';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_audit_no_update
    BEFORE UPDATE ON audit_events
    FOR EACH ROW
    EXECUTE FUNCTION reject_audit_mutation();

CREATE TRIGGER trg_audit_no_delete
    BEFORE DELETE ON audit_events
    FOR EACH ROW
    EXECUTE FUNCTION reject_audit_mutation();

COMMENT ON TABLE audit_events IS '审计事件。允许 INSERT 与按租户 SELECT，触发器禁止 UPDATE 和 DELETE';
COMMENT ON COLUMN audit_events.operator_kind IS 'human: JWT 用户; agent: MCP 委托 token; system: Kafka 或定时任务';

-- ============================================================================
-- 6. 外部适配器配置
-- ============================================================================

CREATE TABLE bank_adapter_configs (
    id SERIAL PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(tenant_id),
    adapter_name TEXT NOT NULL,
    adapter_type TEXT NOT NULL
                 CHECK (adapter_type IN ('kyc', 'account', 'transaction', 'screening')),
    endpoint_url TEXT NOT NULL,
    auth_config JSONB,
    rate_limit_per_second INTEGER DEFAULT 10,
    timeout_seconds INTEGER DEFAULT 30,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_bank_adapter_tenant ON bank_adapter_configs(tenant_id, is_active);

COMMENT ON TABLE bank_adapter_configs IS '银行适配器配置。连接信息只给本地 demo';

CREATE TABLE radix_api_configs (
    id SERIAL PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(tenant_id),
    api_endpoint TEXT NOT NULL,
    api_key_encrypted TEXT NOT NULL,
    enabled_search_kinds TEXT[] DEFAULT ARRAY['litigation', 'asset', 'company', 'pep', 'sanction'],
    rate_limit_per_second INTEGER DEFAULT 5,
    timeout_seconds INTEGER DEFAULT 60,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE radix_api_configs IS 'Radix 外部情报 API 配置';

-- ============================================================================
-- 7. 审核
-- ============================================================================

CREATE TABLE case_reviews (
    id SERIAL PRIMARY KEY,
    review_id TEXT NOT NULL UNIQUE,
    case_id TEXT NOT NULL REFERENCES cases(case_id),
    tenant_id TEXT NOT NULL REFERENCES tenants(tenant_id),
    reviewer_user_id INTEGER NOT NULL REFERENCES users(id),
    reviewer_role TEXT NOT NULL,
    decision TEXT NOT NULL
             CHECK (decision IN ('approve', 'reject', 'request_more_info')),
    comment TEXT,
    previous_review_id TEXT REFERENCES case_reviews(review_id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_case_reviews_case ON case_reviews(case_id, created_at DESC);
CREATE INDEX idx_case_reviews_reviewer ON case_reviews(reviewer_user_id);

CREATE OR REPLACE FUNCTION check_four_eyes()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.previous_review_id IS NOT NULL THEN
        IF EXISTS (
            SELECT 1 FROM case_reviews
            WHERE review_id = NEW.previous_review_id
              AND reviewer_user_id = NEW.reviewer_user_id
        ) THEN
            RAISE EXCEPTION 'Four-eyes principle violated: reviewer % cannot approve twice consecutively', NEW.reviewer_user_id;
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_four_eyes
    BEFORE INSERT ON case_reviews
    FOR EACH ROW
    EXECUTE FUNCTION check_four_eyes();

COMMENT ON TABLE case_reviews IS '案件审核记录。连续两次审核不能是同一人';
