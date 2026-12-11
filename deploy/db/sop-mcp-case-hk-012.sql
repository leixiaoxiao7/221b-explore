-- Deterministic graph for MCP/SOP demo (case-hk-012, trace from 6220001).
-- Apply after scripts/seed-rich-data.sh. Idempotent.

DELETE FROM graph_edges
WHERE case_id = 'case-hk-012';

DELETE FROM graph_nodes
WHERE case_id = 'case-hk-012';

INSERT INTO graph_nodes (node_id, case_id, tenant_id, kind, display_name, props)
VALUES
    (
        'node-subj-case-hk-012-001',
        'case-hk-012',
        'bank-hk-01',
        'subject',
        '客户012',
        '{"name_variants": ["客户012", "Client-012"], "id_no": "440***0123"}'::jsonb
    ),
    (
        'acct:6220001',
        'case-hk-012',
        'bank-hk-01',
        'account',
        '6220001',
        '{"bank": "BOCHK", "currency": "HKD"}'::jsonb
    ),
    (
        'acct:6220002',
        'case-hk-012',
        'bank-hk-01',
        'account',
        '6220002',
        '{"bank": "BOCHK", "currency": "HKD"}'::jsonb
    );

INSERT INTO graph_edges (edge_id, case_id, tenant_id, from_node_id, to_node_id, kind, props)
VALUES
    (
        'edge-owns-case-hk-012-001',
        'case-hk-012',
        'bank-hk-01',
        'node-subj-case-hk-012-001',
        'acct:6220001',
        'owns',
        '{"source": "kyc", "confidence": 1.0}'::jsonb
    ),
    (
        'edge-owns-case-hk-012-002',
        'case-hk-012',
        'bank-hk-01',
        'node-subj-case-hk-012-001',
        'acct:6220002',
        'owns',
        '{"source": "kyc", "confidence": 1.0}'::jsonb
    ),
    (
        'edge-txn-case-hk-012-001',
        'case-hk-012',
        'bank-hk-01',
        'acct:6220001',
        'acct:6220002',
        'transacted',
        jsonb_build_object(
            'amount', 50000000,
            'currency', 'HKD',
            'booked_at', '2024-06-08T10:00:00Z'
        )
    ),
    (
        'edge-txn-case-hk-012-002',
        'case-hk-012',
        'bank-hk-01',
        'acct:6220002',
        'acct:6220001',
        'transacted',
        jsonb_build_object(
            'amount', 12000000,
            'currency', 'HKD',
            'booked_at', '2024-06-12T14:30:00Z'
        )
    );