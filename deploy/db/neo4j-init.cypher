// ============================================================================
// 221b Neo4j 初始化脚本
// Neo4j 5.15+
// ============================================================================

// 1. 创建约束
CREATE CONSTRAINT subject_id IF NOT EXISTS
FOR (s:Subject) REQUIRE s.id IS UNIQUE;

CREATE CONSTRAINT account_id IF NOT EXISTS
FOR (a:Account) REQUIRE a.id IS UNIQUE;

CREATE CONSTRAINT event_id IF NOT EXISTS
FOR (e:Event) REQUIRE e.id IS UNIQUE;

CREATE CONSTRAINT case_id IF NOT EXISTS
FOR (c:Case) REQUIRE c.id IS UNIQUE;

// 2. 创建索引
CREATE INDEX tenant_case_subject_idx IF NOT EXISTS
FOR (s:Subject) ON (s.tenant_id, s.case_id);

CREATE INDEX tenant_case_account_idx IF NOT EXISTS
FOR (a:Account) ON (a.tenant_id, a.case_id);

CREATE INDEX tenant_case_event_idx IF NOT EXISTS
FOR (e:Event) ON (e.tenant_id, e.case_id);

CREATE INDEX account_case_idx IF NOT EXISTS
FOR (a:Account) ON (a.case_id);

// 3. 创建示例数据 (case-demo-2)

// 3.1 创建案件节点
CREATE (c:Case {
    id: "case-demo-2",
    tenant_id: "bank-hk-01",
    state: "investigating",
    created_at: datetime()
});

// 3.2 创建主体节点
CREATE (s:Subject {
    id: "subj-张伟",
    kind: "person",
    display_name: "张伟",
    name_lang: "zh",
    id_no: "440***********1234",
    case_id: "case-demo-2",
    tenant_id: "bank-hk-01",
    created_at: datetime()
});

// 3.3 创建账户节点
CREATE (a1:Account {
    id: "acct-6222-1234",
    display_name: "622****1234",
    account_no: "6222****1234",
    bank: "BOCHK",
    currency: "HKD",
    case_id: "case-demo-2",
    tenant_id: "bank-hk-01",
    created_at: datetime()
});

CREATE (a2:Account {
    id: "acct-8888-5678",
    display_name: "888****5678",
    account_no: "8888****5678",
    bank: "BOCHK",
    currency: "HKD",
    case_id: "case-demo-2",
    tenant_id: "bank-hk-01",
    created_at: datetime()
});

CREATE (a3:Account {
    id: "acct-9999-0000",
    display_name: "999****0000",
    account_no: "9999****0000",
    bank: "SCB",
    currency: "USD",
    case_id: "case-demo-2",
    tenant_id: "bank-hk-01",
    created_at: datetime()
});

// 3.4 创建交易事件节点
CREATE (e1:Event {
    id: "txn-001",
    kind: "transaction",
    display_name: "转账 HKD 50,000",
    amount: 50000.00,
    currency: "HKD",
    occurred_at: datetime("2026-03-15T10:22:00Z"),
    case_id: "case-demo-2",
    tenant_id: "bank-hk-01",
    created_at: datetime()
});

CREATE (e2:Event {
    id: "txn-002",
    kind: "transaction",
    display_name: "转账 USD 6,500",
    amount: 6500.00,
    currency: "USD",
    occurred_at: datetime("2026-03-15T14:30:00Z"),
    case_id: "case-demo-2",
    tenant_id: "bank-hk-01",
    created_at: datetime()
});

// 3.5 创建关系

// 主体拥有账户
MATCH (s:Subject {id: "subj-张伟"}), (a:Account {id: "acct-6222-1234"})
CREATE (s)-[:OWNS {
    source: "kyc",
    source_id: "kyc-doc-123",
    confidence: 1.0,
    valid_from: datetime(),
    created_at: datetime()
}]->(a);

// 账户间转账 (第一跳)
MATCH (from:Account {id: "acct-6222-1234"}), (to:Account {id: "acct-8888-5678"})
CREATE (from)-[:TRANSACTED {
    txn_id: "txn-001",
    amount: 50000.00,
    currency: "HKD",
    occurred_at: datetime("2026-03-15T10:22:00Z"),
    case_id: "case-demo-2",
    created_at: datetime()
}]->(to);

// 账户间转账 (第二跳)
MATCH (from:Account {id: "acct-8888-5678"}), (to:Account {id: "acct-9999-0000"})
CREATE (from)-[:TRANSACTED {
    txn_id: "txn-002",
    amount: 6500.00,
    currency: "USD",
    occurred_at: datetime("2026-03-15T14:30:00Z"),
    case_id: "case-demo-2",
    created_at: datetime()
}]->(to);

// 分层路径标记 (第一跳)
MATCH (from:Account {id: "acct-6222-1234"}), (to:Account {id: "acct-8888-5678"})
CREATE (from)-[:LAYER {
    hop: 1,
    txn_id: "txn-001",
    amount: 50000.00,
    occurred_at: datetime("2026-03-15T10:22:00Z")
}]->(to);

// 分层路径标记 (第二跳)
MATCH (from:Account {id: "acct-8888-5678"}), (to:Account {id: "acct-9999-0000"})
CREATE (from)-[:LAYER {
    hop: 2,
    txn_id: "txn-002",
    amount: 6500.00,
    occurred_at: datetime("2026-03-15T14:30:00Z")
}]->(to);

// 节点属于案件
MATCH (s:Subject {id: "subj-张伟"}), (c:Case {id: "case-demo-2"})
CREATE (s)-[:BELONGS_TO]->(c);

MATCH (a:Account {id: "acct-6222-1234"}), (c:Case {id: "case-demo-2"})
CREATE (a)-[:BELONGS_TO]->(c);

MATCH (a:Account {id: "acct-8888-5678"}), (c:Case {id: "case-demo-2"})
CREATE (a)-[:BELONGS_TO]->(c);

MATCH (a:Account {id: "acct-9999-0000"}), (c:Case {id: "case-demo-2"})
CREATE (a)-[:BELONGS_TO]->(c);

// ============================================================================
// 验证数据
// ============================================================================

// 统计节点数量
MATCH (n) RETURN labels(n)[0] AS node_type, count(n) AS count
ORDER BY count DESC;

// 统计关系数量
MATCH ()-[r]->() RETURN type(r) AS relationship_type, count(r) AS count
ORDER BY count DESC;

// 查看 case-demo-2 的完整子图
MATCH (n {case_id: "case-demo-2"})
RETURN n
LIMIT 25;
