#!/bin/bash
set -euo pipefail

echo "=== 221b Business Database 富数据注入 ==="
echo "生成：多角色、多案件、多交易、完整业务场景"

# 连接信息：业务库跑在 b221-postgres 里，库名是 221b。
BUSINESS_CONTAINER="b221-postgres"
BUSINESS_USER="b221"
BUSINESS_DB="221b"

# 临时SQL文件
TEMP_SQL=$(mktemp)

cat > "$TEMP_SQL" <<'EOSQL'
-- ============================================================================
-- 221b 富数据注入脚本
-- 目标：模拟真实生产环境，包含多角色、多案件、大量交易
-- ============================================================================

-- 清理旧数据（保留schema）
TRUNCATE TABLE
    case_reviews,
    audit_events,
    graph_edges,
    graph_nodes,
    evidences,
    orders,
    alerts,
    cases,
    radix_api_configs,
    bank_adapter_configs,
    role_tool_permission,
    users,
    tenants,
    roles
CASCADE;

-- ============================================================================
-- 0. supervisor 跨租户只读 RLS 迁移（幂等，可重复执行）
--    app.cross_tenant=1 仅由 Go 在 principal 含 supervisor 角色时设置；
--    WITH CHECK 保持写入仍锁定在调用方租户。
-- ============================================================================
DROP POLICY IF EXISTS tenant_isolation ON cases;
CREATE POLICY tenant_isolation ON cases
    FOR ALL
    USING (tenant_id = current_setting('app.tenant_id', TRUE)
           OR current_setting('app.cross_tenant', TRUE) = '1')
    WITH CHECK (tenant_id = current_setting('app.tenant_id', TRUE));

DROP POLICY IF EXISTS tenant_isolation ON alerts;
CREATE POLICY tenant_isolation ON alerts
    FOR ALL
    USING (tenant_id = current_setting('app.tenant_id', TRUE)
           OR current_setting('app.cross_tenant', TRUE) = '1')
    WITH CHECK (tenant_id = current_setting('app.tenant_id', TRUE));

DROP POLICY IF EXISTS tenant_isolation ON orders;
CREATE POLICY tenant_isolation ON orders
    FOR ALL
    USING (tenant_id = current_setting('app.tenant_id', TRUE)
           OR current_setting('app.cross_tenant', TRUE) = '1')
    WITH CHECK (tenant_id = current_setting('app.tenant_id', TRUE));

DROP POLICY IF EXISTS tenant_isolation ON evidences;
CREATE POLICY tenant_isolation ON evidences
    FOR ALL
    USING (tenant_id = current_setting('app.tenant_id', TRUE)
           OR current_setting('app.cross_tenant', TRUE) = '1')
    WITH CHECK (tenant_id = current_setting('app.tenant_id', TRUE));

DROP POLICY IF EXISTS tenant_isolation ON graph_nodes;
CREATE POLICY tenant_isolation ON graph_nodes
    FOR ALL
    USING (tenant_id = current_setting('app.tenant_id', TRUE)
           OR current_setting('app.cross_tenant', TRUE) = '1')
    WITH CHECK (tenant_id = current_setting('app.tenant_id', TRUE));

DROP POLICY IF EXISTS tenant_isolation ON graph_edges;
CREATE POLICY tenant_isolation ON graph_edges
    FOR ALL
    USING (tenant_id = current_setting('app.tenant_id', TRUE)
           OR current_setting('app.cross_tenant', TRUE) = '1')
    WITH CHECK (tenant_id = current_setting('app.tenant_id', TRUE));

DROP POLICY IF EXISTS audit_tenant_read ON audit_events;
CREATE POLICY audit_tenant_read ON audit_events
    FOR SELECT
    USING (tenant_id = current_setting('app.tenant_id', TRUE)
           OR current_setting('app.cross_tenant', TRUE) = '1');

-- ============================================================================
-- 1. 角色体系（4种角色）
-- ============================================================================
INSERT INTO roles (role_name, description) VALUES
('analyst', '内部分析师 - 可立案、调查、查图、调外部接口'),
('mlro', 'MLRO审批官 - 拥有analyst全部权限 + 审批结案权限'),
('external_client', '银行外部用户 - 仅可查看自己租户案件'),
('supervisor', '主管 - 可以查看所有分析师案件，分配案件');

-- ============================================================================
-- 2. 权限矩阵
-- ============================================================================

-- analyst权限（8个工具）
INSERT INTO role_tool_permission (role_id, tool_name)
SELECT r.id, tool FROM roles r,
UNNEST(ARRAY[
    'OpenOrAppend',
    'GetCase',
    'GetGraph',
    'Search',
    'StartInvestigation',
    'CallBankAdapter',
    'CallRadixSearch',
    'UpdateCaseDraft'
]) AS tool
WHERE r.role_name = 'analyst';

-- mlro权限（9个工具，包含审批）
INSERT INTO role_tool_permission (role_id, tool_name)
SELECT r.id, tool FROM roles r,
UNNEST(ARRAY[
    'OpenOrAppend',
    'GetCase',
    'GetGraph',
    'Search',
    'StartInvestigation',
    'CallBankAdapter',
    'CallRadixSearch',
    'UpdateCaseDraft',
    'SubmitReview'
]) AS tool
WHERE r.role_name = 'mlro';

-- supervisor权限（5个工具，查看和分配）
INSERT INTO role_tool_permission (role_id, tool_name)
SELECT r.id, tool FROM roles r,
UNNEST(ARRAY[
    'GetCase',
    'GetGraph',
    'Search',
    'AssignCase',
    'GetCaseList'
]) AS tool
WHERE r.role_name = 'supervisor';

-- external_client权限（仅读取）
INSERT INTO role_tool_permission (role_id, tool_name)
SELECT r.id, tool FROM roles r,
UNNEST(ARRAY['GetCase']) AS tool
WHERE r.role_name = 'external_client';

-- ============================================================================
-- 3. 租户（3个银行客户）
-- ============================================================================
INSERT INTO tenants (tenant_id, name, tier, status) VALUES
('bank-hk-01', '香港银行 A (BOCHK)', 'enterprise', 'active'),
('bank-th-01', '泰国银行 B (SCB Thailand)', 'standard', 'active'),
('bank-sg-01', '新加坡银行 C (DBS)', 'enterprise', 'active');

-- ============================================================================
-- 4. 用户体系（12个用户）
-- ============================================================================

-- 香港银行 A：2个外部用户 + 3个内部员工
INSERT INTO users (username, password_hash, user_kind, tenant_id, role_id, is_active)
SELECT
    u.username,
    '$2a$10$' || u.username || 'HASH',  -- bcrypt示例hash
    u.user_kind,
    u.tenant_id,
    r.id,
    true
FROM (VALUES
    -- 外部用户（银行侧）
    ('hk_client_alice', 'external', 'bank-hk-01', 'external_client'),
    ('hk_client_bob', 'external', 'bank-hk-01', 'external_client'),

    -- 内部员工（221b侧）
    ('analyst_david', 'staff', 'bank-hk-01', 'analyst'),
    ('analyst_emma', 'staff', 'bank-hk-01', 'analyst'),
    ('mlro_frank', 'staff', 'bank-hk-01', 'mlro')
) AS u(username, user_kind, tenant_id, role_name)
JOIN roles r ON r.role_name = u.role_name;

-- 泰国银行 B：2个外部用户 + 2个内部员工
INSERT INTO users (username, password_hash, user_kind, tenant_id, role_id, is_active)
SELECT
    u.username,
    '$2a$10$' || u.username || 'HASH',
    u.user_kind,
    u.tenant_id,
    r.id,
    true
FROM (VALUES
    ('th_client_somchai', 'external', 'bank-th-01', 'external_client'),
    ('th_client_nok', 'external', 'bank-th-01', 'external_client'),
    ('analyst_grace', 'staff', 'bank-th-01', 'analyst'),
    ('mlro_henry', 'staff', 'bank-th-01', 'mlro')
) AS u(username, user_kind, tenant_id, role_name)
JOIN roles r ON r.role_name = u.role_name;

-- 新加坡银行 C：1个外部用户 + 2个内部员工
INSERT INTO users (username, password_hash, user_kind, tenant_id, role_id, is_active)
SELECT
    u.username,
    '$2a$10$' || u.username || 'HASH',
    u.user_kind,
    u.tenant_id,
    r.id,
    true
FROM (VALUES
    ('sg_client_kumar', 'external', 'bank-sg-01', 'external_client'),
    ('analyst_iris', 'staff', 'bank-sg-01', 'analyst'),
    ('mlro_jack', 'staff', 'bank-sg-01', 'mlro')
) AS u(username, user_kind, tenant_id, role_name)
JOIN roles r ON r.role_name = u.role_name;

-- 跨租户主管（可以看所有案件）
INSERT INTO users (username, password_hash, user_kind, tenant_id, role_id, is_active)
SELECT
    'supervisor_linda',
    '$2a$10$supervisor_lindaHASH',
    'staff',
    'bank-hk-01',  -- 主租户
    r.id,
    true
FROM roles r WHERE r.role_name = 'supervisor';

-- ============================================================================
-- 5. 外部适配器配置
-- ============================================================================

-- Bank Adapter配置（每个租户2个）
INSERT INTO bank_adapter_configs (tenant_id, adapter_name, adapter_type, endpoint_url, auth_config, is_active) VALUES
('bank-hk-01', 'hk_bochk_kyc', 'kyc', 'http://mock-bank-api:8080/hk/kyc', '{"type": "mock"}'::jsonb, true),
('bank-hk-01', 'hk_bochk_txn', 'transaction', 'http://mock-bank-api:8080/hk/txn', '{"type": "mock"}'::jsonb, true),
('bank-th-01', 'th_scb_kyc', 'kyc', 'http://mock-bank-api:8080/th/kyc', '{"type": "mock"}'::jsonb, true),
('bank-th-01', 'th_scb_txn', 'transaction', 'http://mock-bank-api:8080/th/txn', '{"type": "mock"}'::jsonb, true),
('bank-sg-01', 'sg_dbs_kyc', 'kyc', 'http://mock-bank-api:8080/sg/kyc', '{"type": "mock"}'::jsonb, true),
('bank-sg-01', 'sg_dbs_txn', 'transaction', 'http://mock-bank-api:8080/sg/txn', '{"type": "mock"}'::jsonb, true);

-- Radix API配置
INSERT INTO radix_api_configs (tenant_id, api_endpoint, api_key_encrypted, is_active) VALUES
('bank-hk-01', 'http://mock-radix-api:9090/hk', 'encrypted-key-hk', true),
('bank-th-01', 'http://mock-radix-api:9090/th', 'encrypted-key-th', true),
('bank-sg-01', 'http://mock-radix-api:9090/sg', 'encrypted-key-sg', true);

-- ============================================================================
-- 6. 案件数据（30个案件，模拟不同状态）
-- ============================================================================

-- 辅助：生成案件ID
CREATE TEMP TABLE temp_cases AS
SELECT
    'case-' || tenant || '-' || LPAD(seq::text, 3, '0') AS case_id,
    tenant_id,
    state,
    priority,
    assigned_to,
    created_offset,
    NOW() - created_offset::interval AS created_at,
    CASE WHEN state = 'done' THEN NOW() - (created_offset::interval / 4) ELSE NULL END AS closed_at
FROM (VALUES
    -- 香港银行 A：15个案件
    ('hk', 'bank-hk-01', 1, 'pending', 90, NULL, '10 days'),
    ('hk', 'bank-hk-01', 2, 'pending', 85, NULL, '9 days'),
    ('hk', 'bank-hk-01', 3, 'pending', 70, NULL, '8 days'),
    ('hk', 'bank-hk-01', 4, 'running', 95, 'analyst_david', '7 days'),
    ('hk', 'bank-hk-01', 5, 'running', 88, 'analyst_david', '6 days'),
    ('hk', 'bank-hk-01', 6, 'running', 82, 'analyst_emma', '5 days'),
    ('hk', 'bank-hk-01', 7, 'running', 78, 'analyst_emma', '4 days'),
    ('hk', 'bank-hk-01', 8, 'waiting_human', 92, 'analyst_david', '3 days'),
    ('hk', 'bank-hk-01', 9, 'waiting_human', 86, 'analyst_emma', '2 days'),
    ('hk', 'bank-hk-01', 10, 'waiting_human', 75, 'analyst_david', '1 day'),
    ('hk', 'bank-hk-01', 11, 'done', 90, 'analyst_david', '15 days'),
    ('hk', 'bank-hk-01', 12, 'done', 85, 'analyst_emma', '14 days'),
    ('hk', 'bank-hk-01', 13, 'done', 80, 'analyst_david', '13 days'),
    ('hk', 'bank-hk-01', 14, 'done', 70, 'analyst_emma', '12 days'),
    ('hk', 'bank-hk-01', 15, 'done', 65, 'analyst_david', '11 days'),

    -- 泰国银行 B：10个案件
    ('th', 'bank-th-01', 1, 'pending', 88, NULL, '8 days'),
    ('th', 'bank-th-01', 2, 'pending', 75, NULL, '7 days'),
    ('th', 'bank-th-01', 3, 'running', 92, 'analyst_grace', '6 days'),
    ('th', 'bank-th-01', 4, 'running', 80, 'analyst_grace', '5 days'),
    ('th', 'bank-th-01', 5, 'waiting_human', 85, 'analyst_grace', '4 days'),
    ('th', 'bank-th-01', 6, 'waiting_human', 78, 'analyst_grace', '3 days'),
    ('th', 'bank-th-01', 7, 'done', 90, 'analyst_grace', '12 days'),
    ('th', 'bank-th-01', 8, 'done', 82, 'analyst_grace', '11 days'),
    ('th', 'bank-th-01', 9, 'done', 76, 'analyst_grace', '10 days'),
    ('th', 'bank-th-01', 10, 'done', 70, 'analyst_grace', '9 days'),

    -- 新加坡银行 C：5个案件
    ('sg', 'bank-sg-01', 1, 'pending', 95, NULL, '5 days'),
    ('sg', 'bank-sg-01', 2, 'running', 88, 'analyst_iris', '4 days'),
    ('sg', 'bank-sg-01', 3, 'waiting_human', 82, 'analyst_iris', '3 days'),
    ('sg', 'bank-sg-01', 4, 'done', 90, 'analyst_iris', '10 days'),
    ('sg', 'bank-sg-01', 5, 'done', 75, 'analyst_iris', '9 days')
) AS t(tenant, tenant_id, seq, state, priority, assigned_to, created_offset);

-- 插入案件
INSERT INTO cases (case_id, tenant_id, state, priority, assigned_to, created_at, updated_at, closed_at, risk_suggestion, report_draft)
SELECT
    case_id,
    tenant_id,
    state,
    priority,
    assigned_to,
    created_at,
    created_at + (created_offset::interval / 2),
    closed_at,
    CASE
        WHEN state IN ('waiting_human', 'done') THEN '高风险客户，建议SAR提交'
        ELSE NULL
    END,
    CASE
        WHEN state IN ('waiting_human', 'done') THEN '基于证据ev-xxx，发现疑似洗钱行为'
        ELSE NULL
    END
FROM temp_cases;

-- ============================================================================
-- 7. 告警数据（每个案件1-2个告警）
-- ============================================================================

INSERT INTO alerts (alert_id, tenant_id, source, severity, occurred_at, case_id, raw)
SELECT
    'al-' || case_id || '-' || alert_seq,
    tenant_id,
    (ARRAY['screening', 'payment_message', 'kyc', 'case_system'])[1 + (random() * 3)::int],
    (ARRAY['high', 'medium', 'low'])[1 + (random() * 2)::int],
    created_at - interval '1 hour',
    case_id,
    jsonb_build_object(
        'alert_type', (ARRAY['pep', 'sanction', 'layering', 'structuring'])[1 + (random() * 3)::int],
        'subject', '客户' || RIGHT(case_id, 3),
        'amount', (random() * 1000000)::int
    )
FROM (
    SELECT
        case_id,
        tenant_id,
        created_at,
        generate_series(1, 1 + floor(random() * 2)::int) AS alert_seq
    FROM temp_cases
) t;

-- ============================================================================
-- 8. 交易数据（每个案件3-10笔交易）
-- ============================================================================

INSERT INTO orders (order_id, case_id, tenant_id, account_no, counterparty_no, amount, currency, direction, booked_at, data_source, raw)
SELECT
    'ord-' || case_id || '-' || LPAD(order_seq::text, 3, '0'),
    case_id,
    tenant_id,
    '622' || LPAD((random() * 10000)::int::text, 4, '0') || '****' || LPAD((random() * 10000)::int::text, 4, '0'),
    '888' || LPAD((random() * 10000)::int::text, 4, '0') || '****' || LPAD((random() * 10000)::int::text, 4, '0'),
    (5000 + random() * 995000)::numeric(20, 2),
    CASE
        WHEN tenant_id = 'bank-hk-01' THEN 'HKD'
        WHEN tenant_id = 'bank-th-01' THEN 'THB'
        WHEN tenant_id = 'bank-sg-01' THEN 'SGD'
    END,
    (ARRAY['credit', 'debit'])[1 + (random())::int],
    created_at - (order_seq || ' hours')::interval,
    'alert_embedded',
    jsonb_build_object(
        'channel', (ARRAY['atm', 'online', 'counter', 'mobile'])[1 + (random() * 3)::int],
        'ip', '192.168.' || (random() * 255)::int || '.' || (random() * 255)::int
    )
FROM (
    SELECT
        case_id,
        tenant_id,
        created_at,
        generate_series(1, 3 + (random() * 7)::int) AS order_seq
    FROM temp_cases
    WHERE state != 'pending'  -- pending案件还没交易数据
) t;

-- ============================================================================
-- 9. 证据数据（每个运行中的案件2-5个证据）
-- ============================================================================

INSERT INTO evidences (evidence_id, case_id, tenant_id, source, source_id, source_system, content, review_status, reviewed_by, reviewed_at)
SELECT
    'ev-' || case_id || '-' || LPAD(ev_seq::text, 3, '0'),
    case_id,
    tenant_id,
    (ARRAY['bank_kyc_adapter', 'bank_account_adapter', 'radix_search', 'manual_upload'])[1 + (random() * 3)::int],
    'ext-' || (random() * 100000)::int,
    CASE
        WHEN tenant_id = 'bank-hk-01' THEN 'bank_core_hk_v2'
        WHEN tenant_id = 'bank-th-01' THEN 'bank_core_th_v3'
        WHEN tenant_id = 'bank-sg-01' THEN 'bank_core_sg_v1'
    END,
    jsonb_build_object(
        'type', (ARRAY['kyc_profile', 'account_info', 'litigation', 'asset'])[1 + (random() * 3)::int],
        'risk_level', (ARRAY['low', 'medium', 'high'])[1 + (random() * 2)::int],
        'details', '详细证据内容...'
    ),
    CASE
        WHEN state = 'done' THEN 'confirmed'
        WHEN state = 'waiting_human' THEN (ARRAY['pending', 'confirmed'])[1 + (random())::int]
        ELSE 'pending'
    END,
    assigned_to,
    CASE
        WHEN state = 'done' THEN created_at + interval '2 days'
        ELSE NULL
    END
FROM (
    SELECT
        tc.case_id,
        tc.tenant_id,
        tc.state,
        tc.assigned_to,
        tc.created_at,
        generate_series(1, 2 + (random() * 3)::int) AS ev_seq
    FROM temp_cases tc
    WHERE tc.state IN ('running', 'waiting_human', 'done')
) t;

-- ============================================================================
-- 10. 图节点数据（每个有证据的案件4-8个节点）
-- ============================================================================

-- subject节点
INSERT INTO graph_nodes (node_id, case_id, tenant_id, kind, display_name, props, derived_from_evidence_id)
SELECT
    'node-subj-' || case_id || '-001',
    case_id,
    tenant_id,
    'subject',
    '客户' || RIGHT(case_id, 3),
    jsonb_build_object(
        'name_variants', ARRAY['客户' || RIGHT(case_id, 3), 'Client-' || RIGHT(case_id, 3)],
        'id_no', '440***' || LPAD((random() * 10000)::int::text, 4, '0')
    ),
    NULL
FROM temp_cases
WHERE state IN ('running', 'waiting_human', 'done');

-- account节点（每个案件2-4个账户）
INSERT INTO graph_nodes (node_id, case_id, tenant_id, kind, display_name, props, derived_from_order_id)
SELECT
    'node-acct-' || case_id || '-' || LPAD(acct_seq::text, 3, '0'),
    case_id,
    tenant_id,
    'account',
    '622' || LPAD((random() * 10000)::int::text, 4, '0') || '****' || LPAD((random() * 10000)::int::text, 4, '0'),
    jsonb_build_object(
        'bank', CASE
            WHEN tenant_id = 'bank-hk-01' THEN 'BOCHK'
            WHEN tenant_id = 'bank-th-01' THEN 'SCB'
            WHEN tenant_id = 'bank-sg-01' THEN 'DBS'
        END,
        'currency', CASE
            WHEN tenant_id = 'bank-hk-01' THEN 'HKD'
            WHEN tenant_id = 'bank-th-01' THEN 'THB'
            WHEN tenant_id = 'bank-sg-01' THEN 'SGD'
        END
    ),
    NULL
FROM (
    SELECT
        case_id,
        tenant_id,
        generate_series(1, 2 + (random() * 2)::int) AS acct_seq
    FROM temp_cases
    WHERE state IN ('running', 'waiting_human', 'done')
) t;

-- ============================================================================
-- 11. 图边数据（账户之间的转账关系）
-- ============================================================================

INSERT INTO graph_edges (edge_id, case_id, tenant_id, from_node_id, to_node_id, kind, props, derived_from_order_id)
SELECT
    'edge-' || n1.case_id || '-' || ROW_NUMBER() OVER (PARTITION BY n1.case_id ORDER BY random()),
    n1.case_id,
    n1.tenant_id,
    n1.node_id,
    n2.node_id,
    'transacted',
    jsonb_build_object(
        'amount', ((10000 + random() * 990000) * 100)::bigint,  -- minor units（分），与 Go AmountMinor 对齐
        'currency', CASE
            WHEN n1.tenant_id = 'bank-hk-01' THEN 'HKD'
            WHEN n1.tenant_id = 'bank-th-01' THEN 'THB'
            WHEN n1.tenant_id = 'bank-sg-01' THEN 'SGD'
        END,
        'booked_at', NOW() - (random() * 10 || ' days')::interval
    ),
    NULL
FROM graph_nodes n1
JOIN graph_nodes n2 ON n1.case_id = n2.case_id AND n1.node_id < n2.node_id
WHERE n1.kind = 'account' AND n2.kind = 'account'
  AND random() < 0.5;  -- 50%概率生成边

-- subject owns account 边
INSERT INTO graph_edges (edge_id, case_id, tenant_id, from_node_id, to_node_id, kind, props)
SELECT
    'edge-owns-' || s.case_id || '-' || ROW_NUMBER() OVER (PARTITION BY s.case_id ORDER BY a.node_id),
    s.case_id,
    s.tenant_id,
    s.node_id,
    a.node_id,
    'owns',
    jsonb_build_object('source', 'kyc', 'confidence', 1.0)
FROM graph_nodes s
JOIN graph_nodes a ON s.case_id = a.case_id
WHERE s.kind = 'subject' AND a.kind = 'account';

-- ============================================================================
-- 12. 审计事件（每个案件3-10条审计记录）
-- ============================================================================

INSERT INTO audit_events (tenant_id, case_id, operator_user_id, operator_kind, action, target_type, target_id, result, created_at)
SELECT
    c.tenant_id,
    c.case_id,
    u.id,
    CASE
        WHEN action_type IN ('alert_received', 'case_state_changed') THEN 'system'
        WHEN action_type IN ('bank_adapter_called', 'risk_suggestion_updated') THEN 'agent'
        ELSE 'human'
    END,
    action_type,
    'case',
    c.case_id,
    'success',
    c.created_at + (action_seq || ' hours')::interval
FROM temp_cases c
CROSS JOIN LATERAL (VALUES
    (1, 'alert_received'),
    (2, 'case_created'),
    (3, 'investigation_started'),
    (4, 'bank_adapter_called'),
    (5, 'evidence_confirmed'),
    (6, 'risk_suggestion_updated'),
    (7, 'case_state_changed')
) AS actions(action_seq, action_type)
LEFT JOIN users u ON u.username = c.assigned_to
WHERE c.state != 'pending' OR action_type IN ('alert_received', 'case_created');

-- ============================================================================
-- 13. 审核记录（done状态的案件都有MLRO审批记录）
-- ============================================================================

INSERT INTO case_reviews (review_id, case_id, tenant_id, reviewer_user_id, reviewer_role, decision, comment, created_at)
SELECT
    'rev-' || c.case_id || '-001',
    c.case_id,
    c.tenant_id,
    u.id,
    'mlro',
    (ARRAY['approve', 'approve', 'approve', 'reject'])[1 + (random() * 3)::int],  -- 75%批准
    '已审阅报告，' || CASE
        WHEN random() < 0.75 THEN '批准提交SAR'
        ELSE '需补充证据'
    END,
    c.closed_at
FROM temp_cases c
JOIN users u ON u.tenant_id = c.tenant_id AND u.user_kind = 'staff'
JOIN roles r ON u.role_id = r.id AND r.role_name = 'mlro'
WHERE c.state = 'done';

-- ============================================================================
-- 统计报告
-- ============================================================================

SELECT '=== 数据注入完成 ===' AS status;

SELECT '租户数量' AS metric, COUNT(*)::text AS value FROM tenants
UNION ALL
SELECT '用户数量', COUNT(*)::text FROM users
UNION ALL
SELECT '案件数量', COUNT(*)::text FROM cases
UNION ALL
SELECT '告警数量', COUNT(*)::text FROM alerts
UNION ALL
SELECT '交易数量', COUNT(*)::text FROM orders
UNION ALL
SELECT '证据数量', COUNT(*)::text FROM evidences
UNION ALL
SELECT '图节点数量', COUNT(*)::text FROM graph_nodes
UNION ALL
SELECT '图边数量', COUNT(*)::text FROM graph_edges
UNION ALL
SELECT '审计事件数量', COUNT(*)::text FROM audit_events
UNION ALL
SELECT '审核记录数量', COUNT(*)::text FROM case_reviews;

SELECT '=== 案件状态分布 ===' AS status;
SELECT state, COUNT(*) AS count FROM cases GROUP BY state ORDER BY state;

SELECT '=== 各租户案件数量 ===' AS status;
SELECT t.name, COUNT(c.case_id) AS case_count
FROM tenants t
LEFT JOIN cases c ON t.tenant_id = c.tenant_id
GROUP BY t.name
ORDER BY case_count DESC;

SELECT '=== 分析师工作负载 ===' AS status;
SELECT
    COALESCE(c.assigned_to, 'unassigned') AS analyst,
    COUNT(*) AS active_cases
FROM cases c
WHERE c.state IN ('running', 'waiting_human')
GROUP BY c.assigned_to
ORDER BY active_cases DESC;

SELECT '=== 各角色可见案件数（白板登录身份预期） ===' AS status;
SELECT r.role_name, COUNT(c.case_id) AS visible_cases
FROM roles r
LEFT JOIN cases c
  ON (r.role_name IN ('analyst', 'mlro', 'external_client') AND c.tenant_id = 'bank-hk-01')
  OR r.role_name = 'supervisor'
GROUP BY r.role_name
ORDER BY r.role_name;

-- 清理临时表
DROP TABLE temp_cases;

EOSQL

# 执行SQL
echo "正在执行SQL脚本..."
docker exec -i "$BUSINESS_CONTAINER" psql -U "$BUSINESS_USER" -d "$BUSINESS_DB" -v ON_ERROR_STOP=1 < "$TEMP_SQL"

# 清理临时文件
rm "$TEMP_SQL"

# ============================================================================
# Neo4j 同步：把 PG 的 graph_nodes/graph_edges 生成 Cypher 写入 b221-neo4j。
# 白板 GetGraph 优先读 Neo4j，这一步保证两边是同一份图。
# 容器没起时跳过，白板自动回落 PG 图。
# 注意：cypher-shell 必须带 -e LANG=C.UTF-8，否则容器无 LANG 默认 ASCII，
# 中文会被逐字节写成替换符（乱码）。
# ============================================================================
NEO4J_CONTAINER="b221-neo4j"
NEO4J_USER="neo4j"
NEO4J_PASSWORD="dev-password"

if docker ps --format '{{.Names}}' | grep -qx "$NEO4J_CONTAINER"; then
    echo ""
    echo "=== 同步图数据到 Neo4j（$NEO4J_CONTAINER）==="

    # 1) 清空旧图 + 约束/索引（幂等）
    docker exec -e LANG=C.UTF-8 "$NEO4J_CONTAINER" cypher-shell -u "$NEO4J_USER" -p "$NEO4J_PASSWORD" \
        "MATCH (n) DETACH DELETE n"
    docker exec -e LANG=C.UTF-8 "$NEO4J_CONTAINER" cypher-shell -u "$NEO4J_USER" -p "$NEO4J_PASSWORD" \
        "CREATE CONSTRAINT subject_id IF NOT EXISTS FOR (s:Subject) REQUIRE s.id IS UNIQUE"
    docker exec -e LANG=C.UTF-8 "$NEO4J_CONTAINER" cypher-shell -u "$NEO4J_USER" -p "$NEO4J_PASSWORD" \
        "CREATE CONSTRAINT account_id IF NOT EXISTS FOR (a:Account) REQUIRE a.id IS UNIQUE"
    docker exec -e LANG=C.UTF-8 "$NEO4J_CONTAINER" cypher-shell -u "$NEO4J_USER" -p "$NEO4J_PASSWORD" \
        "CREATE INDEX subject_case_idx IF NOT EXISTS FOR (s:Subject) ON (s.tenant_id, s.case_id)"
    docker exec -e LANG=C.UTF-8 "$NEO4J_CONTAINER" cypher-shell -u "$NEO4J_USER" -p "$NEO4J_PASSWORD" \
        "CREATE INDEX account_case_idx IF NOT EXISTS FOR (a:Account) ON (a.tenant_id, a.case_id)"

    # 2) 由 PG 生成节点 Cypher（Neo4j 属性只能是基本类型/数组，props 打平到节点属性；
    #    本脚本注入的值不含单引号，%L 的 SQL 转义即 Cypher 字面量）
    GEN_SQL=$(mktemp)
    cat > "$GEN_SQL" <<'EONGEN'
SELECT format(
    'MERGE (n:%s {id: %L}) SET n.case_id = %L, n.tenant_id = %L, n.kind = %L, n.display_name = %L SET n += apoc.convert.fromJsonMap(''%s'');',
    CASE kind WHEN 'subject' THEN 'Subject' WHEN 'account' THEN 'Account' ELSE 'Node' END,
    node_id, case_id, tenant_id, kind, display_name, COALESCE(props::text, '{}')
) FROM graph_nodes ORDER BY node_id;
EONGEN
    docker exec -i "$BUSINESS_CONTAINER" psql -U "$BUSINESS_USER" -d "$BUSINESS_DB" -At -f - < "$GEN_SQL" \
        | docker exec -i -e LANG=C.UTF-8 "$NEO4J_CONTAINER" cypher-shell -u "$NEO4J_USER" -p "$NEO4J_PASSWORD" --format plain
    rm "$GEN_SQL"

    # 3) 由 PG 生成边 Cypher（owns→OWNS, transacted→TRANSACTED；props 同样打平）
    GEN_SQL=$(mktemp)
    cat > "$GEN_SQL" <<'EOEGEN'
SELECT CASE kind
    WHEN 'owns' THEN format(
        'MATCH (s:Subject {id: %L}), (a:Account {id: %L}) MERGE (s)-[r:OWNS {id: %L}]->(a) SET r.kind = ''owns'' SET r += apoc.convert.fromJsonMap(''%s'');',
        from_node_id, to_node_id, edge_id, COALESCE(props::text, '{}'))
    WHEN 'transacted' THEN format(
        'MATCH (a:Account {id: %L}), (b:Account {id: %L}) MERGE (a)-[r:TRANSACTED {id: %L}]->(b) SET r.kind = ''transacted'' SET r += apoc.convert.fromJsonMap(''%s'');',
        from_node_id, to_node_id, edge_id, COALESCE(props::text, '{}'))
    ELSE format(
        'MATCH (x {id: %L}), (y {id: %L}) MERGE (x)-[r:RELATED {id: %L}]->(y) SET r.kind = %L SET r += apoc.convert.fromJsonMap(''%s'');',
        from_node_id, to_node_id, edge_id, kind, COALESCE(props::text, '{}'))
END FROM graph_edges ORDER BY edge_id;
EOEGEN
    docker exec -i "$BUSINESS_CONTAINER" psql -U "$BUSINESS_USER" -d "$BUSINESS_DB" -At -f - < "$GEN_SQL" \
        | docker exec -i -e LANG=C.UTF-8 "$NEO4J_CONTAINER" cypher-shell -u "$NEO4J_USER" -p "$NEO4J_PASSWORD" --format plain
    rm "$GEN_SQL"

    # 4) 数量核对
    PG_COUNTS=$(docker exec "$BUSINESS_CONTAINER" psql -U "$BUSINESS_USER" -d "$BUSINESS_DB" -At -c \
        "SELECT count(*) FROM graph_nodes UNION ALL SELECT count(*) FROM graph_edges")
    NEO_COUNTS=$(docker exec -e LANG=C.UTF-8 "$NEO4J_CONTAINER" cypher-shell -u "$NEO4J_USER" -p "$NEO4J_PASSWORD" --format plain \
        "MATCH (n) RETURN count(n) AS total UNION ALL MATCH ()-[r]->() RETURN count(r) AS total" | grep -E '^[0-9]+$')
    echo "PG   (nodes/edges): $(echo "$PG_COUNTS" | tr '\n' '/')"
    echo "Neo4j(nodes/edges): $(echo "$NEO_COUNTS" | tr '\n' '/')"
else
    echo ""
    echo "=== 未检测到 $NEO4J_CONTAINER，跳过 Neo4j 同步（白板将回落 PG 图）==="
fi

echo ""
echo "=== 富数据注入完成 ==="
echo ""
echo "📊 生成数据概览："
echo "  - 4种角色：analyst, mlro, supervisor, external_client"
echo "  - 3个租户：香港银行、泰国银行、新加坡银行"
echo "  - 12个用户：7个内部员工 + 5个外部客户"
echo "  - 30个案件：不同状态分布"
echo "  - ~200笔交易：每个案件3-10笔"
echo "  - ~100条证据：KYC、账户信息、诉讼记录"
echo "  - ~150个图节点：客户、账户"
echo "  - ~100条图边：owns、transacted关系"
echo "  - ~200条审计事件：完整操作轨迹"
echo ""
echo "🔑 测试账号（白板演示身份同此）："
echo "  内部分析师：analyst_david, analyst_emma, analyst_grace, analyst_iris"
echo "  MLRO审批：mlro_frank, mlro_henry, mlro_jack"
echo "  主管：supervisor_linda（跨租户只读）"
echo "  外部客户：hk_client_alice, th_client_somchai, sg_client_kumar"
echo ""
echo "🔄 下一步："
echo "  1. 验证数据：./scripts/verify-business-db.sh"
echo "  2. 测试查询：docker exec -it b221-postgres psql -U b221 -d 221b"
echo "  3. Neo4j 浏览器：http://localhost:7474（neo4j/dev-password，图已同步）"
echo "  4. 白板演示：B221_DEV_LOGIN=1 起 Go 后端，http://127.0.0.1:5173 选择演示身份"
echo "  5. Kafka模拟：准备将案件数据转为Kafka消息格式"
echo "  6. RabbitMQ模拟：准备将调查任务转为RabbitMQ消息"
echo ""
