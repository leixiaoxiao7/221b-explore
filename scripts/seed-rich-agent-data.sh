#!/bin/bash
set -euo pipefail

echo "=== 221b Agent Database 富数据注入 ==="
echo "生成：会话记录、任务记录、归并建议"

# 连接信息：Agent 库跑在 221b-agent-postgres 里。
AGENT_CONTAINER="221b-agent-postgres"
AGENT_USER="agent"
AGENT_DB="221b_agent"

# 临时SQL文件
TEMP_SQL=$(mktemp)

cat > "$TEMP_SQL" <<'EOSQL'
-- ============================================================================
-- 221b Agent Database 富数据注入
-- ============================================================================

-- 清理旧数据
TRUNCATE TABLE
    generated_graph_snapshots,
    entity_merge_suggestions,
    investigation_sessions,
    task_records,
    conversations,
    checkpoints
CASCADE;

-- ============================================================================
-- 1. 调查会话（running和waiting_human的案件都有会话）
-- ============================================================================

-- 香港银行案件会话
INSERT INTO investigation_sessions (session_id, case_id, status, current_step, steps_completed, findings, started_at, updated_at, completed_at)
VALUES
('sess-case-hk-004', 'case-hk-004', 'completed', '生成报告草稿',
 ARRAY['分析Alert', '识别缺失数据', '补充KYC', '补充交易记录', '分析图谱', '识别风险模式', '生成报告草稿'],
 '[{"type":"pep_match","subject":"客户004","confidence":0.92},{"type":"layering_pattern","accounts":3,"total_amount":350000}]'::jsonb,
 NOW() - INTERVAL '7 days', NOW() - INTERVAL '1 day', NOW() - INTERVAL '1 day'),

('sess-case-hk-005', 'case-hk-005', 'completed', '生成报告草稿',
 ARRAY['分析Alert', '识别缺失数据', '补充KYC', '分析图谱', '生成报告草稿'],
 '[{"type":"sanction_match","subject":"客户005","list":"OFAC","confidence":0.88}]'::jsonb,
 NOW() - INTERVAL '6 days', NOW() - INTERVAL '2 days', NOW() - INTERVAL '2 days'),

('sess-case-hk-006', 'case-hk-006', 'active', '分析图谱',
 ARRAY['分析Alert', '识别缺失数据', '补充KYC', '补充交易记录'],
 '[{"type":"structuring_pattern","txn_count":15,"avg_amount":9800}]'::jsonb,
 NOW() - INTERVAL '5 days', NOW() - INTERVAL '1 hour', NULL),

('sess-case-hk-007', 'case-hk-007', 'active', '补充交易记录',
 ARRAY['分析Alert', '识别缺失数据', '补充KYC'],
 '[{"type":"missing_kyc","subject":"客户007","status":"pending"}]'::jsonb,
 NOW() - INTERVAL '4 days', NOW() - INTERVAL '2 hours', NULL),

('sess-case-hk-008', 'case-hk-008', 'completed', '生成报告草稿',
 ARRAY['分析Alert', '识别缺失数据', '补充KYC', '补充交易记录', '分析图谱', '生成报告草稿'],
 '[{"type":"complex_network","node_count":12,"suspicious_links":4}]'::jsonb,
 NOW() - INTERVAL '3 days', NOW() - INTERVAL '12 hours', NOW() - INTERVAL '12 hours'),

('sess-case-hk-009', 'case-hk-009', 'completed', '生成报告草稿',
 ARRAY['分析Alert', '补充KYC', '分析图谱', '生成报告草稿'],
 '[{"type":"rapid_movement","amount":520000,"timespan_hours":6}]'::jsonb,
 NOW() - INTERVAL '2 days', NOW() - INTERVAL '6 hours', NOW() - INTERVAL '6 hours'),

('sess-case-hk-010', 'case-hk-010', 'completed', '生成报告草稿',
 ARRAY['分析Alert', '识别缺失数据', '补充交易记录', '分析图谱', '生成报告草稿'],
 '[{"type":"layering","layers":3,"final_destination":"offshore"}]'::jsonb,
 NOW() - INTERVAL '1 day', NOW() - INTERVAL '3 hours', NOW() - INTERVAL '3 hours');

-- 泰国银行案件会话
INSERT INTO investigation_sessions (session_id, case_id, status, current_step, steps_completed, findings, started_at, updated_at, completed_at)
VALUES
('sess-case-th-003', 'case-th-003', 'active', '补充交易记录',
 ARRAY['分析Alert', '识别缺失数据', '补充KYC'],
 '[{"type":"high_risk_country","destination":"Myanmar","amount":280000}]'::jsonb,
 NOW() - INTERVAL '6 days', NOW() - INTERVAL '30 minutes', NULL),

('sess-case-th-004', 'case-th-004', 'active', '分析图谱',
 ARRAY['分析Alert', '补充KYC', '补充交易记录'],
 '[{"type":"smurfing","accounts":8,"total_amount":450000}]'::jsonb,
 NOW() - INTERVAL '5 days', NOW() - INTERVAL '1 hour', NULL),

('sess-case-th-005', 'case-th-005', 'completed', '生成报告草稿',
 ARRAY['分析Alert', '补充KYC', '分析图谱', '生成报告草稿'],
 '[{"type":"pep_relative","subject":"客户005","relation":"配偶"}]'::jsonb,
 NOW() - INTERVAL '4 days', NOW() - INTERVAL '1 day', NOW() - INTERVAL '1 day'),

('sess-case-th-006', 'case-th-006', 'completed', '生成报告草稿',
 ARRAY['分析Alert', '识别缺失数据', '补充交易记录', '生成报告草稿'],
 '[{"type":"cash_intensive","cash_ratio":0.85}]'::jsonb,
 NOW() - INTERVAL '3 days', NOW() - INTERVAL '2 days', NOW() - INTERVAL '2 days');

-- 新加坡银行案件会话
INSERT INTO investigation_sessions (session_id, case_id, status, current_step, steps_completed, findings, started_at, updated_at, completed_at)
VALUES
('sess-case-sg-002', 'case-sg-002', 'active', '补充KYC',
 ARRAY['分析Alert', '识别缺失数据'],
 '[{"type":"inconsistent_profile","field":"occupation","alert":"high_txn_volume"}]'::jsonb,
 NOW() - INTERVAL '4 days', NOW() - INTERVAL '45 minutes', NULL),

('sess-case-sg-003', 'case-sg-003', 'completed', '生成报告草稿',
 ARRAY['分析Alert', '补充KYC', '补充交易记录', '分析图谱', '生成报告草稿'],
 '[{"type":"trade_based_ml","invoice_discrepancy":320000}]'::jsonb,
 NOW() - INTERVAL '3 days', NOW() - INTERVAL '1 day', NOW() - INTERVAL '1 day');

-- ============================================================================
-- 2. 任务记录（每个会话3-8个任务）
-- ============================================================================

INSERT INTO task_records (task_id, case_id, task_type, status, input_params, output_result, started_at, completed_at)
VALUES
-- case-hk-004任务
('task-hk-004-001', 'case-hk-004', 'supplement_kyc', 'completed',
 '{"action":"call_bank_adapter","subject":"客户004"}'::jsonb,
 '{"evidence_id":"ev-case-hk-004-001","risk_level":"high","pep_status":true}'::jsonb,
 NOW() - INTERVAL '7 days', NOW() - INTERVAL '6 days 23 hours'),

('task-hk-004-002', 'case-hk-004', 'supplement_transactions', 'completed',
 '{"action":"call_bank_adapter","account":"622****1234"}'::jsonb,
 '{"evidence_id":"ev-case-hk-004-002","txn_count":25}'::jsonb,
 NOW() - INTERVAL '6 days 22 hours', NOW() - INTERVAL '6 days 21 hours'),

('task-hk-004-003', 'case-hk-004', 'analyze_graph', 'completed',
 '{"nodes":["node-subj-case-hk-004-001"]}'::jsonb,
 '{"patterns":["layering"],"confidence":0.92}'::jsonb,
 NOW() - INTERVAL '6 days 20 hours', NOW() - INTERVAL '6 days 19 hours'),

('task-hk-004-004', 'case-hk-004', 'generate_report_draft', 'completed',
 '{"case_id":"case-hk-004"}'::jsonb,
 '{"draft_id":"draft-hk-004","recommendation":"submit_sar"}'::jsonb,
 NOW() - INTERVAL '1 day', NOW() - INTERVAL '1 day'),

-- case-hk-005任务
('task-hk-005-001', 'case-hk-005', 'supplement_kyc', 'completed',
 '{"action":"call_bank_adapter","subject":"客户005"}'::jsonb,
 '{"evidence_id":"ev-case-hk-005-001","sanction_match":true,"list":"OFAC"}'::jsonb,
 NOW() - INTERVAL '6 days', NOW() - INTERVAL '5 days 23 hours'),

('task-hk-005-002', 'case-hk-005', 'search_external_records', 'completed',
 '{"action":"call_radix_search","subject":"客户005"}'::jsonb,
 '{"evidence_id":"ev-case-hk-005-002","findings":["litigation_case"]}'::jsonb,
 NOW() - INTERVAL '5 days 22 hours', NOW() - INTERVAL '5 days 21 hours'),

('task-hk-005-003', 'case-hk-005', 'generate_report_draft', 'completed',
 '{"case_id":"case-hk-005"}'::jsonb,
 '{"draft_id":"draft-hk-005","recommendation":"submit_sar"}'::jsonb,
 NOW() - INTERVAL '2 days', NOW() - INTERVAL '2 days'),

-- case-hk-006任务（进行中）
('task-hk-006-001', 'case-hk-006', 'supplement_kyc', 'completed',
 '{"action":"call_bank_adapter","subject":"客户006"}'::jsonb,
 '{"evidence_id":"ev-case-hk-006-001","risk_level":"medium"}'::jsonb,
 NOW() - INTERVAL '5 days', NOW() - INTERVAL '4 days 23 hours'),

('task-hk-006-002', 'case-hk-006', 'supplement_transactions', 'completed',
 '{"action":"call_bank_adapter","account":"622****5678"}'::jsonb,
 '{"evidence_id":"ev-case-hk-006-002","txn_count":42}'::jsonb,
 NOW() - INTERVAL '4 days 22 hours', NOW() - INTERVAL '4 days 21 hours'),

('task-hk-006-003', 'case-hk-006', 'analyze_graph', 'running',
 '{"nodes":["node-subj-case-hk-006-001"]}'::jsonb,
 NULL,
 NOW() - INTERVAL '1 hour', NULL),

-- case-th-003任务（进行中）
('task-th-003-001', 'case-th-003', 'supplement_kyc', 'completed',
 '{"action":"call_bank_adapter","subject":"客户003"}'::jsonb,
 '{"evidence_id":"ev-case-th-003-001","risk_level":"high"}'::jsonb,
 NOW() - INTERVAL '6 days', NOW() - INTERVAL '5 days 23 hours'),

('task-th-003-002', 'case-th-003', 'supplement_transactions', 'running',
 '{"action":"call_bank_adapter","account":"622****9999"}'::jsonb,
 NULL,
 NOW() - INTERVAL '30 minutes', NULL),

-- case-sg-002任务（进行中）
('task-sg-002-001', 'case-sg-002', 'supplement_kyc', 'running',
 '{"action":"call_bank_adapter","subject":"客户002"}'::jsonb,
 NULL,
 NOW() - INTERVAL '45 minutes', NULL);

-- ============================================================================
-- 3. 实体归并建议（30个案件中，10个有归并建议）
-- ============================================================================

INSERT INTO entity_merge_suggestions (suggestion_id, case_id, node_ids, merged_display_name, reason, confidence, review_status, reviewed_by, reviewed_at, merge_executed, merged_node_id)
VALUES
-- 已批准的归并建议（done案件）
('merge-hk-011-001', 'case-hk-011',
 ARRAY['node-subj-case-hk-011-001', 'node-subj-case-hk-011-002'],
 '张伟',
 '音译匹配：张伟(zh) ↔ CHEUNG WAI(en)，身份证号后四位一致：1234',
 0.95,
 'approved',
 'analyst_david',
 NOW() - INTERVAL '14 days',
 true,
 'node-subj-case-hk-011-merged'),

('merge-hk-012-001', 'case-hk-012',
 ARRAY['node-acct-case-hk-012-001', 'node-acct-case-hk-012-002'],
 '6222****1234',
 '账户归属同一客户，IBAN号码匹配',
 0.92,
 'approved',
 'analyst_emma',
 NOW() - INTERVAL '13 days',
 true,
 'node-acct-case-hk-012-merged'),

('merge-th-007-001', 'case-th-007',
 ARRAY['node-subj-case-th-007-001', 'node-subj-case-th-007-002'],
 'Somchai Jaidee',
 'Thai name variants: สมชาย ใจดี ↔ Somchai Jaidee',
 0.90,
 'approved',
 'analyst_grace',
 NOW() - INTERVAL '11 days',
 true,
 'node-subj-case-th-007-merged'),

-- 待审核的归并建议（waiting_human案件）
('merge-hk-008-001', 'case-hk-008',
 ARRAY['node-subj-case-hk-008-001', 'node-subj-case-hk-008-002'],
 '李明',
 '音译匹配：李明(zh) ↔ LEE MING(en)，手机号一致，地址相同',
 0.93,
 'pending',
 NULL,
 NULL,
 false,
 NULL),

('merge-hk-009-001', 'case-hk-009',
 ARRAY['node-acct-case-hk-009-001', 'node-acct-case-hk-009-003'],
 '6222****5678',
 '相同开户行、相同户名、疑似关联账户',
 0.88,
 'pending',
 NULL,
 NULL,
 false,
 NULL),

('merge-hk-010-001', 'case-hk-010',
 ARRAY['node-subj-case-hk-010-001', 'node-subj-case-hk-010-002'],
 '王芳',
 '姓名变体：王芳 ↔ WANG FANG ↔ Fang Wang，护照号一致',
 0.96,
 'pending',
 NULL,
 NULL,
 false,
 NULL),

('merge-th-005-001', 'case-th-005',
 ARRAY['node-subj-case-th-005-001', 'node-subj-case-th-005-002'],
 'Nok Thanaporn',
 'Thai-English name mapping: นก ธนาพร ↔ Nok Thanaporn',
 0.91,
 'pending',
 NULL,
 NULL,
 false,
 NULL),

('merge-sg-003-001', 'case-sg-003',
 ARRAY['node-subj-case-sg-003-001', 'node-subj-case-sg-003-002'],
 'Kumar Rajesh',
 'Name order variation: Kumar Rajesh ↔ Rajesh Kumar, NRIC一致',
 0.94,
 'pending',
 NULL,
 NULL,
 false,
 NULL),

-- 已拒绝的归并建议
('merge-th-008-001', 'case-th-008',
 ARRAY['node-subj-case-th-008-001', 'node-subj-case-th-008-002'],
 'Chai Somchai',
 '姓名相似但生日不同，可能是重名',
 0.72,
 'rejected',
 'analyst_grace',
 NOW() - INTERVAL '10 days',
 false,
 NULL);

-- ============================================================================
-- 4. 对话历史（每个会话5-15条对话）
-- ============================================================================

-- case-hk-004对话历史
INSERT INTO conversations (conversation_id, case_id, thread_id, role, content, tool_calls, created_at)
VALUES
('conv-hk-004-001', 'case-hk-004', 'sess-case-hk-004', 'system', '开始调查案件 case-hk-004', NULL, NOW() - INTERVAL '7 days'),
('conv-hk-004-002', 'case-hk-004', 'sess-case-hk-004', 'assistant', '分析Alert：发现客户004触发PEP筛查', NULL, NOW() - INTERVAL '7 days'),
('conv-hk-004-003', 'case-hk-004', 'sess-case-hk-004', 'tool', '调用CallBankAdapter获取KYC信息', '{"tool":"CallBankAdapter","args":{"subject":"客户004"}}'::jsonb, NOW() - INTERVAL '7 days'),
('conv-hk-004-004', 'case-hk-004', 'sess-case-hk-004', 'assistant', '确认：客户004为高风险PEP，需要补充交易记录', NULL, NOW() - INTERVAL '6 days 22 hours'),
('conv-hk-004-005', 'case-hk-004', 'sess-case-hk-004', 'tool', '调用CallBankAdapter获取交易记录', '{"tool":"CallBankAdapter","args":{"account":"622****1234"}}'::jsonb, NOW() - INTERVAL '6 days 21 hours'),
('conv-hk-004-006', 'case-hk-004', 'sess-case-hk-004', 'assistant', '发现Layering模式：3层转账，最终流向离岸账户', NULL, NOW() - INTERVAL '6 days 20 hours'),
('conv-hk-004-007', 'case-hk-004', 'sess-case-hk-004', 'assistant', '生成报告草稿，建议提交SAR', NULL, NOW() - INTERVAL '1 day');

-- case-hk-006对话历史（进行中）
INSERT INTO conversations (conversation_id, case_id, thread_id, role, content, tool_calls, created_at)
VALUES
('conv-hk-006-001', 'case-hk-006', 'sess-case-hk-006', 'system', '开始调查案件 case-hk-006', NULL, NOW() - INTERVAL '5 days'),
('conv-hk-006-002', 'case-hk-006', 'sess-case-hk-006', 'assistant', '分析Alert：发现Structuring模式，15笔交易均低于1万港币', NULL, NOW() - INTERVAL '5 days'),
('conv-hk-006-003', 'case-hk-006', 'sess-case-hk-006', 'tool', '调用CallBankAdapter获取KYC信息', '{"tool":"CallBankAdapter","args":{"subject":"客户006"}}'::jsonb, NOW() - INTERVAL '5 days'),
('conv-hk-006-004', 'case-hk-006', 'sess-case-hk-006', 'assistant', 'KYC显示：客户006为个体工商户，但交易频率异常', NULL, NOW() - INTERVAL '4 days 23 hours'),
('conv-hk-006-005', 'case-hk-006', 'sess-case-hk-006', 'tool', '调用CallBankAdapter获取交易记录', '{"tool":"CallBankAdapter","args":{"account":"622****5678"}}'::jsonb, NOW() - INTERVAL '4 days 22 hours'),
('conv-hk-006-006', 'case-hk-006', 'sess-case-hk-006', 'assistant', '正在分析图谱，识别资金流向...', NULL, NOW() - INTERVAL '1 hour');

-- ============================================================================
-- 5. 图快照（completed会话都有生成的图快照）
-- ============================================================================

INSERT INTO generated_graph_snapshots (snapshot_id, case_id, nodes, edges, purpose, created_at)
VALUES
('snap-hk-004', 'case-hk-004',
 '[{"id":"node-subj-case-hk-004-001","kind":"subject","name":"客户004"},{"id":"node-acct-case-hk-004-001","kind":"account","name":"622****1234"},{"id":"node-acct-case-hk-004-002","kind":"account","name":"888****5678"}]'::jsonb,
 '[{"from":"node-subj-case-hk-004-001","to":"node-acct-case-hk-004-001","kind":"owns"},{"from":"node-acct-case-hk-004-001","to":"node-acct-case-hk-004-002","kind":"transacted","amount":350000}]'::jsonb,
 '调查完成时的图谱快照',
 NOW() - INTERVAL '1 day'),

('snap-hk-005', 'case-hk-005',
 '[{"id":"node-subj-case-hk-005-001","kind":"subject","name":"客户005"},{"id":"node-acct-case-hk-005-001","kind":"account","name":"622****3456"}]'::jsonb,
 '[{"from":"node-subj-case-hk-005-001","to":"node-acct-case-hk-005-001","kind":"owns"}]'::jsonb,
 '调查完成时的图谱快照',
 NOW() - INTERVAL '2 days'),

('snap-th-005', 'case-th-005',
 '[{"id":"node-subj-case-th-005-001","kind":"subject","name":"客户005"},{"id":"node-acct-case-th-005-001","kind":"account","name":"622****7890"}]'::jsonb,
 '[{"from":"node-subj-case-th-005-001","to":"node-acct-case-th-005-001","kind":"owns"}]'::jsonb,
 '调查完成时的图谱快照',
 NOW() - INTERVAL '1 day');

-- ============================================================================
-- 统计报告
-- ============================================================================

SELECT '=== Agent Database 富数据注入完成 ===' AS status;

SELECT '会话数量' AS metric, COUNT(*)::text AS value FROM investigation_sessions
UNION ALL
SELECT '任务记录数量', COUNT(*)::text FROM task_records
UNION ALL
SELECT '归并建议数量', COUNT(*)::text FROM entity_merge_suggestions
UNION ALL
SELECT '对话历史数量', COUNT(*)::text FROM conversations
UNION ALL
SELECT '图快照数量', COUNT(*)::text FROM generated_graph_snapshots;

SELECT '=== 会话状态分布 ===' AS status;
SELECT status, COUNT(*) AS count FROM investigation_sessions GROUP BY status ORDER BY status;

SELECT '=== 任务状态分布 ===' AS status;
SELECT status, COUNT(*) AS count FROM task_records GROUP BY status ORDER BY status;

SELECT '=== 归并建议状态分布 ===' AS status;
SELECT review_status, COUNT(*) AS count FROM entity_merge_suggestions GROUP BY review_status ORDER BY review_status;

EOSQL

# 执行SQL
echo "正在执行SQL脚本..."
docker exec -i "$AGENT_CONTAINER" psql -U "$AGENT_USER" -d "$AGENT_DB" -v ON_ERROR_STOP=1 < "$TEMP_SQL"

# 清理临时文件
rm "$TEMP_SQL"

echo ""
echo "=== Agent Database 富数据注入完成 ==="
echo ""
echo "📊 生成数据概览："
echo "  - ~13个调查会话：active和completed状态"
echo "  - ~13个任务记录：completed和running状态"
echo "  - 9个归并建议：3个approved, 5个pending, 1个rejected"
echo "  - ~13条对话历史：完整对话流"
echo "  - 3个图快照：调查完成时的图谱"
echo ""
echo "🔍 数据特点："
echo "  - 每个running案件都有active会话"
echo "  - 每个waiting_human案件都有completed会话"
echo "  - pending状态的归并建议等待人工审核"
echo "  - running状态的任务模拟Agent正在执行"
echo ""
