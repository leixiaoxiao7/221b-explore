-- ============================================================================
-- 221b 种子数据
-- 测试租户、用户、案件、证据
-- ============================================================================

-- 1. 测试租户
INSERT INTO tenants (tenant_id, name, tier, status, created_at)
VALUES
    ('bank-hk-01', '香港银行 A', 'enterprise', 'active', now()),
    ('bank-th-01', '泰国银行 B', 'standard', 'active', now());

-- 2. 测试用户
INSERT INTO users (user_id, tenant_id, email, name, roles, status, created_at)
VALUES
    ('alice', 'bank-hk-01', 'alice@bank-hk-01.com', 'Alice Chen', ARRAY['analyst', 'mlro'], 'active', now()),
    ('bob', 'bank-hk-01', 'bob@bank-hk-01.com', 'Bob Wong', ARRAY['mlro'], 'active', now()),
    ('charlie', 'bank-th-01', 'charlie@bank-th-01.com', 'Charlie Smith', ARRAY['analyst'], 'active', now());

-- 3. 测试案件
INSERT INTO cases (case_id, tenant_id, state, priority, created_at)
VALUES
    ('case-demo-1', 'bank-hk-01', 'pending', 80, now() - interval '2 days'),
    ('case-demo-2', 'bank-hk-01', 'investigating', 90, now() - interval '1 day'),
    ('case-demo-3', 'bank-th-01', 'waiting_human', 70, now() - interval '12 hours');

-- 更新 case-demo-2 的调查信息
UPDATE cases
SET assigned_to = 'alice',
    run_id = 'run-demo-001',
    risk_score = 85,
    risk_suggestion = '疑似分层洗钱：账户间快速流转大额资金'
WHERE case_id = 'case-demo-2';

-- 4. 告警去重记录
INSERT INTO alert_dedup (tenant_id, alert_id, case_id, created_at)
VALUES
    ('bank-hk-01', 'al-demo-001', 'case-demo-1', now() - interval '2 days'),
    ('bank-hk-01', 'al-demo-002', 'case-demo-2', now() - interval '1 day'),
    ('bank-th-01', 'al-demo-003', 'case-demo-3', now() - interval '12 hours');

-- 5. 测试证据
INSERT INTO evidence (evidence_id, case_id, tenant_id, source, source_id, kind, title, summary, details, status, reviewed_by, reviewed_at, created_at)
VALUES
    (
        'ev-demo-001',
        'case-demo-2',
        'bank-hk-01',
        'screening',
        'pep-12345',
        'hit',
        'PEP 命中：张伟',
        '政治公众人物，2020-2023 任职某市副市长',
        '{"name": "张伟", "position": "副市长", "region": "广东省某市", "term": "2020-01-01 至 2023-12-31"}'::JSONB,
        'accepted',
        'alice',
        now() - interval '18 hours',
        now() - interval '20 hours'
    ),
    (
        'ev-demo-002',
        'case-demo-2',
        'bank-hk-01',
        'radix',
        'litigation-67890',
        'litigation',
        '诉讼记录：民事纠纷',
        '民事诉讼 1 起，涉及金额 50 万元',
        '{"case_no": "2023-0001", "amount": 500000, "currency": "CNY", "status": "settled"}'::JSONB,
        'pending',
        NULL,
        NULL,
        now() - interval '15 hours'
    ),
    (
        'ev-demo-003',
        'case-demo-2',
        'bank-hk-01',
        'observation',
        'txn-path-001',
        'path',
        '资金路径：A → B → C',
        '三跳转账，金额递减，疑似分层',
        '{"hops": 3, "total_amount": 150000, "currency": "HKD", "accounts": ["acct-6222-1234", "acct-8888-5678", "acct-9999-0000"]}'::JSONB,
        'accepted',
        'alice',
        now() - interval '10 hours',
        now() - interval '12 hours'
    );

-- 6. 审核记录
INSERT INTO reviews (review_id, case_id, tenant_id, actor, role, decision, comment, previous_review_id, created_at)
VALUES
    (
        'rev-demo-001',
        'case-demo-2',
        'bank-hk-01',
        'alice',
        'analyst',
        'request_more',
        '需要补充账户持有人的 KYC 文档',
        NULL,
        now() - interval '6 hours'
    );

-- 7. 调查动作记录
INSERT INTO investigation_actions (action_id, case_id, tenant_id, problem_id, problem_name, tool_name, tool_params, result, output_summary, evidence_ids, accepted, accepted_by, accepted_at, created_at)
VALUES
    (
        'act-demo-001',
        'case-demo-2',
        'bank-hk-01',
        'prob-layering',
        '分层洗钱检测',
        'trace_funds',
        '{"from_account": "acct-6222-1234", "max_hops": 5, "min_amount": 1000}'::JSONB,
        'success',
        '发现 3 跳资金路径，总金额 150,000 HKD',
        ARRAY['ev-demo-003'],
        true,
        'alice',
        now() - interval '10 hours',
        now() - interval '12 hours'
    ),
    (
        'act-demo-002',
        'case-demo-2',
        'bank-hk-01',
        'prob-pep-check',
        'PEP 筛查',
        'search',
        '{"name": "张伟", "id_no": "440***********1234", "kinds": ["pep", "sanction"]}'::JSONB,
        'success',
        'PEP 命中：张伟，副市长',
        ARRAY['ev-demo-001'],
        true,
        'alice',
        now() - interval '18 hours',
        now() - interval '20 hours'
    );

-- 8. 审计事件
INSERT INTO audit_events (tenant_id, thread_id, actor, action, target, result, ip_address, request_id, before_state, after_state, created_at)
VALUES
    (
        'bank-hk-01',
        'case-demo-2',
        'system',
        'create_case',
        'case:case-demo-2',
        'success',
        '192.168.1.100'::INET,
        'req-001',
        NULL,
        '{"state": "pending"}'::JSONB,
        now() - interval '1 day'
    ),
    (
        'bank-hk-01',
        'case-demo-2',
        'alice',
        'start_investigation',
        'case:case-demo-2',
        'success',
        '192.168.1.101'::INET,
        'req-002',
        '{"state": "pending"}'::JSONB,
        '{"state": "investigating", "assigned_to": "alice", "run_id": "run-demo-001"}'::JSONB,
        now() - interval '22 hours'
    ),
    (
        'bank-hk-01',
        'case-demo-2',
        'alice',
        'submit_review',
        'review:rev-demo-001',
        'success',
        '192.168.1.101'::INET,
        'req-003',
        '{"state": "investigating"}'::JSONB,
        '{"state": "waiting_human"}'::JSONB,
        now() - interval '6 hours'
    );

-- ============================================================================
-- 验证数据
-- ============================================================================

-- 统计各表记录数
SELECT 'tenants' AS table_name, COUNT(*) AS row_count FROM tenants
UNION ALL
SELECT 'users', COUNT(*) FROM users
UNION ALL
SELECT 'cases', COUNT(*) FROM cases
UNION ALL
SELECT 'alert_dedup', COUNT(*) FROM alert_dedup
UNION ALL
SELECT 'evidence', COUNT(*) FROM evidence
UNION ALL
SELECT 'reviews', COUNT(*) FROM reviews
UNION ALL
SELECT 'investigation_actions', COUNT(*) FROM investigation_actions
UNION ALL
SELECT 'audit_events', COUNT(*) FROM audit_events;
