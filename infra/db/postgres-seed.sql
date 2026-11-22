-- ============================================================================
-- 221b Business Database 种子数据 v2.1
-- 本地 demo。password_hash 与 api_key_encrypted 是占位值，不是可用口令。
-- ============================================================================

INSERT INTO roles (role_name, description) VALUES
('analyst', '内部分析师 - 可立案、调查、查图、调外部接口'),
('mlro', 'MLRO审批官 - 拥有analyst全部权限 + 审批结案权限'),
('external_client', '银行外部用户 - 仅可查看自己租户案件，禁止调外部接口');

INSERT INTO role_tool_permission (role_id, tool_name)
SELECT r.id, tool
FROM roles r,
UNNEST(ARRAY[
    'OpenOrAppend',
    'GetCase',
    'GetGraph',
    'Search',
    'StartInvestigation',
    'CallBankAdapter',
    'CallRadixSearch',
    'ConfirmEntityMerge'
]) AS tool
WHERE r.role_name = 'analyst';

INSERT INTO role_tool_permission (role_id, tool_name)
SELECT r.id, tool
FROM roles r,
UNNEST(ARRAY[
    'OpenOrAppend',
    'GetCase',
    'GetGraph',
    'Search',
    'StartInvestigation',
    'CallBankAdapter',
    'CallRadixSearch',
    'ConfirmEntityMerge',
    'SubmitReview'
]) AS tool
WHERE r.role_name = 'mlro';

INSERT INTO role_tool_permission (role_id, tool_name)
SELECT r.id, tool
FROM roles r,
UNNEST(ARRAY['GetCase']) AS tool
WHERE r.role_name = 'external_client';

INSERT INTO tenants (tenant_id, name, tier, max_cases, max_users, status) VALUES
('bank-hk-01', '香港银行 A', 'enterprise', 1000, 50, 'active'),
('bank-th-01', '泰国银行 B', 'standard', 200, 20, 'active');

INSERT INTO users (username, password_hash, user_kind, tenant_id, role_id, is_active)
SELECT
    u.username,
    'demo-hash-' || u.username,
    u.user_kind,
    u.tenant_id,
    r.id,
    true
FROM (VALUES
    ('alice', 'staff', 'bank-hk-01', 'analyst'),
    ('bob', 'staff', 'bank-hk-01', 'mlro'),
    ('charlie', 'external', 'bank-th-01', 'external_client')
) AS u(username, user_kind, tenant_id, role_name)
JOIN roles r ON r.role_name = u.role_name;

INSERT INTO cases (case_id, tenant_id, state, priority, assigned_to, created_at) VALUES
('case-demo-001', 'bank-hk-01', 'pending', 80, NULL, NOW() - INTERVAL '2 days'),
('case-demo-002', 'bank-hk-01', 'running', 90, 'alice', NOW() - INTERVAL '1 day'),
('case-demo-003', 'bank-th-01', 'waiting_human', 70, 'charlie', NOW() - INTERVAL '12 hours');

INSERT INTO alerts (alert_id, tenant_id, source, severity, occurred_at, case_id, raw) VALUES
('al-demo-001', 'bank-hk-01', 'screening', 'high', NOW() - INTERVAL '2 days', 'case-demo-001',
 '{"alert_type": "pep", "subject": "张伟"}'::jsonb),
('al-demo-002', 'bank-hk-01', 'payment_message', 'medium', NOW() - INTERVAL '1 day', 'case-demo-002',
 '{"alert_type": "layering", "amount": 50000}'::jsonb);

INSERT INTO orders (
    order_id, case_id, tenant_id, account_no, counterparty_no,
    amount, currency, direction, booked_at, data_source
) VALUES
('ord-demo-001', 'case-demo-002', 'bank-hk-01', '6222****1234', '888****5678',
 50000.00, 'HKD', 'debit', NOW() - INTERVAL '1 day', 'alert_embedded'),
('ord-demo-002', 'case-demo-002', 'bank-hk-01', '888****5678', '999****0000',
 45000.00, 'HKD', 'debit', NOW() - INTERVAL '23 hours', 'alert_embedded');

INSERT INTO evidences (
    evidence_id, case_id, tenant_id, source, source_id, source_system, content, review_status, reviewed_by
) VALUES
('ev-demo-001', 'case-demo-002', 'bank-hk-01', 'bank_kyc_adapter', 'kyc-12345', 'bank_core_v2',
 '{"type": "kyc_profile", "subject_name": "张伟", "risk_level": "high", "pep_status": true}'::jsonb,
 'confirmed', 'alice'),
('ev-demo-002', 'case-demo-002', 'bank-hk-01', 'radix_search', 'lit-67890', 'radix_api',
 '{"type": "litigation", "case_no": "2023-粤01民初123", "amount": 500000, "defendant": "张伟"}'::jsonb,
 'pending', NULL);

INSERT INTO graph_nodes (node_id, case_id, tenant_id, kind, display_name, props, derived_from_order_id) VALUES
('node-acct-001', 'case-demo-002', 'bank-hk-01', 'account', '6222****1234',
 '{"account_no": "6222****1234", "bank": "BOCHK", "currency": "HKD"}'::jsonb, 'ord-demo-001'),
('node-acct-002', 'case-demo-002', 'bank-hk-01', 'account', '888****5678',
 '{"account_no": "888****5678", "bank": "BOCHK", "currency": "HKD"}'::jsonb, 'ord-demo-001'),
('node-acct-003', 'case-demo-002', 'bank-hk-01', 'account', '999****0000',
 '{"account_no": "999****0000", "bank": "SCB", "currency": "HKD"}'::jsonb, 'ord-demo-002'),
('node-subj-001', 'case-demo-002', 'bank-hk-01', 'subject', '张伟',
 '{"name_variants": ["张伟", "CHEUNG WAI"], "id_no": "440***1234"}'::jsonb, NULL);

INSERT INTO graph_edges (
    edge_id, case_id, tenant_id, from_node_id, to_node_id, kind, props, derived_from_order_id
) VALUES
('edge-001', 'case-demo-002', 'bank-hk-01', 'node-subj-001', 'node-acct-001', 'owns',
 '{"source": "kyc", "confidence": 1.0}'::jsonb, NULL),
('edge-002', 'case-demo-002', 'bank-hk-01', 'node-acct-001', 'node-acct-002', 'transacted',
 jsonb_build_object(
     'order_id', 'ord-demo-001',
     'amount', 50000,
     'currency', 'HKD',
     'booked_at', NOW() - INTERVAL '1 day'
 ), 'ord-demo-001'),
('edge-003', 'case-demo-002', 'bank-hk-01', 'node-acct-002', 'node-acct-003', 'transacted',
 jsonb_build_object(
     'order_id', 'ord-demo-002',
     'amount', 45000,
     'currency', 'HKD',
     'booked_at', NOW() - INTERVAL '23 hours'
 ), 'ord-demo-002');

INSERT INTO audit_events (
    tenant_id, case_id, operator_user_id, operator_kind, action,
    target_type, target_id, result, created_at
)
SELECT
    'bank-hk-01',
    'case-demo-002',
    u.id,
    'human',
    action_name,
    'case',
    'case-demo-002',
    'success',
    NOW() - INTERVAL '1 day'
FROM users u
CROSS JOIN (VALUES ('case_created'), ('investigation_started')) AS actions(action_name)
WHERE u.username = 'alice';

INSERT INTO bank_adapter_configs (
    tenant_id, adapter_name, adapter_type, endpoint_url, auth_config, is_active
) VALUES
('bank-hk-01', 'hk_bank_a_kyc', 'kyc', 'http://mock-bank-api:8080/kyc',
 '{"type": "mock"}'::jsonb, true),
('bank-hk-01', 'hk_bank_a_txn', 'transaction', 'http://mock-bank-api:8080/transactions',
 '{"type": "mock"}'::jsonb, true);

INSERT INTO radix_api_configs (tenant_id, api_endpoint, api_key_encrypted, is_active) VALUES
('bank-hk-01', 'http://mock-radix-api:9090', 'mock-api-key-encrypted', true);
