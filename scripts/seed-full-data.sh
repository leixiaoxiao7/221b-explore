#!/usr/bin/env bash
# 221b 全量种子数据注入脚本
# 覆盖 PostgreSQL、Neo4j、Redis、Redpanda 的完整演示数据

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# 检查容器状态
check_container() {
    local container_name=$1
    if docker ps --format '{{.Names}}' | grep -q "^${container_name}$"; then
        return 0
    else
        return 1
    fi
}

# 等待容器健康
wait_for_healthy() {
    local container_name=$1
    local max_wait=${2:-60}
    local waited=0

    log_info "等待 $container_name 健康检查..."

    while [ $waited -lt $max_wait ]; do
        if docker ps --format '{{.Names}}\t{{.Status}}' | grep "$container_name" | grep -q "healthy"; then
            log_success "$container_name 已就绪"
            return 0
        fi
        sleep 2
        waited=$((waited + 2))
    done

    log_error "$container_name 在 ${max_wait}s 内未就绪"
    return 1
}

# ============================================
# PostgreSQL 种子数据
# ============================================
seed_postgres() {
    log_info "注入 PostgreSQL 种子数据..."

    if ! check_container "b221-postgres"; then
        log_error "PostgreSQL 容器未运行，请先执行: docker-compose up -d postgres"
        return 1
    fi

    # 等待容器就绪
    wait_for_healthy "b221-postgres" 30

    # 清空 v2.1 业务表后重灌 deploy/db/seed.sql
    log_info "清空现有数据..."
    docker exec b221-postgres psql -U b221 -d 221b -v ON_ERROR_STOP=1 -c "
        TRUNCATE TABLE
            graph_edges,
            graph_nodes,
            evidences,
            orders,
            alerts,
            case_reviews,
            audit_events,
            bank_adapter_configs,
            radix_api_configs,
            cases,
            users,
            role_tool_permission,
            roles,
            tenants
        RESTART IDENTITY CASCADE;
    "

    docker exec -i b221-postgres psql -U b221 -d 221b -v ON_ERROR_STOP=1 \
        < "$PROJECT_ROOT/deploy/db/seed.sql"

    if [ $? -eq 0 ]; then
        log_success "PostgreSQL 种子数据注入完成"

        log_info "数据统计："
        docker exec b221-postgres psql -U b221 -d 221b -t -c "
            SELECT '  - 案件数: ' || COUNT(*) FROM cases UNION ALL
            SELECT '  - 证据数: ' || COUNT(*) FROM evidences UNION ALL
            SELECT '  - 交易数: ' || COUNT(*) FROM orders UNION ALL
            SELECT '  - 图节点数: ' || COUNT(*) FROM graph_nodes;
        "
    else
        log_error "PostgreSQL 种子数据注入失败"
        return 1
    fi
}

# ============================================
# Neo4j 种子数据
# ============================================
seed_neo4j() {
    log_info "注入 Neo4j 种子数据..."

    if ! check_container "b221-neo4j"; then
        log_error "Neo4j 容器未运行，请先执行: docker-compose up -d neo4j"
        return 1
    fi

    # 等待容器就绪
    wait_for_healthy "b221-neo4j" 60

    # 清空现有数据
    log_info "清空 Neo4j 现有数据..."
    docker exec b221-neo4j cypher-shell -u neo4j -p dev-password -d neo4j \
        "MATCH (n) DETACH DELETE n;" 2>/dev/null || true

    # 注入图数据
    cat <<'CYPHER' | docker exec -i b221-neo4j cypher-shell -u neo4j -p dev-password -d neo4j
// ============================================
// 221b Neo4j 完整图数据
// ============================================

// 创建约束和索引
CREATE CONSTRAINT account_id IF NOT EXISTS FOR (a:Account) REQUIRE a.id IS UNIQUE;
CREATE CONSTRAINT subject_id IF NOT EXISTS FOR (s:Subject) REQUIRE s.id IS UNIQUE;
CREATE INDEX account_tenant IF NOT EXISTS FOR (a:Account) ON (a.tenant_id);
CREATE INDEX account_case IF NOT EXISTS FOR (a:Account) ON (a.case_id);

// ============================================
// 场景 1：香港骡子账户网络
// ============================================

// 账户节点
CREATE (hk001:Account {
    id: 'HK001',
    tenant_id: 'bank-hk-01',
    case_id: 'case-demo-001',
    account_no: 'HK001',
    display_name: '张伟 (HK001)',
    kind: 'personal',
    created_at: datetime('2026-03-15T09:00:00Z')
});

CREATE (hk002:Account {
    id: 'HK002',
    tenant_id: 'bank-hk-01',
    case_id: 'case-demo-001',
    account_no: 'HK002',
    display_name: '李明 (HK002)',
    kind: 'personal',
    created_at: datetime('2026-03-15T09:00:00Z')
});

CREATE (hk003:Account {
    id: 'HK003',
    tenant_id: 'bank-hk-01',
    case_id: 'case-demo-001',
    account_no: 'HK003',
    display_name: '王芳 (HK003)',
    kind: 'personal',
    created_at: datetime('2026-03-15T09:00:00Z')
});

CREATE (hk004:Account {
    id: 'HK004',
    tenant_id: 'bank-hk-01',
    case_id: 'case-demo-001',
    account_no: 'HK004',
    display_name: 'Lucky Star Trading (HK004)',
    kind: 'corporate',
    created_at: datetime('2026-03-15T09:00:00Z')
});

// 主体节点
CREATE (subj_hk001:Subject {
    id: 'subj-hk-001',
    tenant_id: 'bank-hk-01',
    case_id: 'case-demo-001',
    name_zh: '张伟',
    name_en: 'ZHANG Wei',
    kind: 'person',
    created_at: datetime('2026-03-15T09:00:00Z')
});

CREATE (subj_hk002:Subject {
    id: 'subj-hk-002',
    tenant_id: 'bank-hk-01',
    case_id: 'case-demo-001',
    name_zh: '李明',
    name_en: 'LI Ming',
    kind: 'person',
    created_at: datetime('2026-03-15T09:00:00Z')
});

CREATE (subj_hk003:Subject {
    id: 'subj-hk-003',
    tenant_id: 'bank-hk-01',
    case_id: 'case-demo-001',
    name_zh: '王芳',
    name_en: 'WANG Fang',
    kind: 'person',
    created_at: datetime('2026-03-15T09:00:00Z')
});

CREATE (subj_hk004:Subject {
    id: 'subj-hk-004',
    tenant_id: 'bank-hk-01',
    case_id: 'case-demo-001',
    name_zh: 'Lucky Star Trading Ltd',
    name_en: 'Lucky Star Trading Ltd',
    kind: 'company',
    created_at: datetime('2026-03-15T09:00:00Z')
});

// 主体拥有账户关系
MATCH (s:Subject {id: 'subj-hk-001'}), (a:Account {id: 'HK001'})
CREATE (s)-[:OWNS {source: 'kyc', confidence: 1.0}]->(a);

MATCH (s:Subject {id: 'subj-hk-002'}), (a:Account {id: 'HK002'})
CREATE (s)-[:OWNS {source: 'kyc', confidence: 1.0}]->(a);

MATCH (s:Subject {id: 'subj-hk-003'}), (a:Account {id: 'HK003'})
CREATE (s)-[:OWNS {source: 'kyc', confidence: 1.0}]->(a);

MATCH (s:Subject {id: 'subj-hk-004'}), (a:Account {id: 'HK004'})
CREATE (s)-[:OWNS {source: 'company_registry', confidence: 1.0}]->(a);

// 交易关系（场景 1）
MATCH (from:Account {id: 'HK001'}), (to:Account {id: 'HK002'})
CREATE (from)-[:TRANSACTED {
    txn_id: 'txn-001',
    amount: 5000000,
    currency: 'HKD',
    occurred_at: datetime('2026-03-15T10:22:15Z'),
    case_id: 'case-demo-001'
}]->(to);

MATCH (from:Account {id: 'HK001'}), (to:Account {id: 'HK003'})
CREATE (from)-[:TRANSACTED {
    txn_id: 'txn-002',
    amount: 3000000,
    currency: 'HKD',
    occurred_at: datetime('2026-03-15T10:45:30Z'),
    case_id: 'case-demo-001'
}]->(to);

MATCH (from:Account {id: 'HK002'}), (to:Account {id: 'HK004'})
CREATE (from)-[:TRANSACTED {
    txn_id: 'txn-003',
    amount: 4800000,
    currency: 'HKD',
    occurred_at: datetime('2026-03-15T14:10:22Z'),
    case_id: 'case-demo-001'
}]->(to);

MATCH (from:Account {id: 'HK003'}), (to:Account {id: 'HK004'})
CREATE (from)-[:TRANSACTED {
    txn_id: 'txn-004',
    amount: 2900000,
    currency: 'HKD',
    occurred_at: datetime('2026-03-15T14:25:18Z'),
    case_id: 'case-demo-001'
}]->(to);

// ============================================
// 场景 2：跨境洗钱链路
// ============================================

CREATE (th001:Account {
    id: 'TH001',
    tenant_id: 'bank-hk-01',
    case_id: 'case-demo-002',
    account_no: 'TH001',
    display_name: 'SOMCHAI Wiraphon (TH001)',
    kind: 'personal',
    country: 'TH',
    created_at: datetime('2026-03-18T11:30:00Z')
});

CREATE (th002:Account {
    id: 'TH002',
    tenant_id: 'bank-hk-01',
    case_id: 'case-demo-002',
    account_no: 'TH002',
    display_name: 'Sunshine Import Co. (TH002)',
    kind: 'corporate',
    country: 'TH',
    created_at: datetime('2026-03-18T11:30:00Z')
});

CREATE (sg001:Account {
    id: 'SG001',
    tenant_id: 'bank-hk-01',
    case_id: 'case-demo-002',
    account_no: 'SG001',
    display_name: 'TAN Mei Ling (SG001)',
    kind: 'personal',
    country: 'SG',
    created_at: datetime('2026-03-18T11:30:00Z')
});

CREATE (cn001:Account {
    id: 'CN001',
    tenant_id: 'bank-hk-01',
    case_id: 'case-demo-002',
    account_no: 'CN001',
    display_name: '赵强 (CN001)',
    kind: 'personal',
    country: 'CN',
    created_at: datetime('2026-03-18T11:30:00Z')
});

// 跨境交易链（连接场景 1）
MATCH (from:Account {id: 'HK004'}), (to:Account {id: 'TH001'})
CREATE (from)-[:TRANSACTED {
    txn_id: 'txn-005',
    amount: 7500000,
    currency: 'HKD',
    occurred_at: datetime('2026-03-16T09:05:00Z'),
    case_id: 'case-demo-001',
    cross_border: true
}]->(to);

MATCH (from:Account {id: 'TH001'}), (to:Account {id: 'TH002'})
CREATE (from)-[:TRANSACTED {
    txn_id: 'txn-006',
    amount: 7000000,
    currency: 'HKD',
    occurred_at: datetime('2026-03-16T15:20:00Z'),
    case_id: 'case-demo-002'
}]->(to);

MATCH (from:Account {id: 'TH002'}), (to:Account {id: 'SG001'})
CREATE (from)-[:TRANSACTED {
    txn_id: 'txn-007',
    amount: 6800000,
    currency: 'HKD',
    occurred_at: datetime('2026-03-17T10:15:00Z'),
    case_id: 'case-demo-002',
    cross_border: true
}]->(to);

MATCH (from:Account {id: 'SG001'}), (to:Account {id: 'CN001'})
CREATE (from)-[:TRANSACTED {
    txn_id: 'txn-008',
    amount: 6500000,
    currency: 'HKD',
    occurred_at: datetime('2026-03-18T08:30:00Z'),
    case_id: 'case-demo-002',
    cross_border: true
}]->(to);

// ============================================
// 场景 3：PEP 高风险关联
// ============================================

CREATE (hk005:Account {
    id: 'HK005',
    tenant_id: 'bank-hk-01',
    case_id: 'case-demo-003',
    account_no: 'HK005',
    display_name: '陈建国 (HK005)',
    kind: 'personal',
    risk_level: 'high',
    pep: true,
    created_at: datetime('2026-03-21T14:00:00Z')
});

CREATE (hk006:Account {
    id: 'HK006',
    tenant_id: 'bank-hk-01',
    case_id: 'case-demo-003',
    account_no: 'HK006',
    display_name: 'Eastern Development Ltd (HK006)',
    kind: 'corporate',
    created_at: datetime('2026-03-21T14:00:00Z')
});

CREATE (hk007:Account {
    id: 'HK007',
    tenant_id: 'bank-hk-01',
    case_id: 'case-demo-003',
    account_no: 'HK007',
    display_name: '林雅文 (HK007)',
    kind: 'personal',
    created_at: datetime('2026-03-21T14:00:00Z')
});

CREATE (sg002:Account {
    id: 'SG002',
    tenant_id: 'bank-hk-01',
    case_id: 'case-demo-003',
    account_no: 'SG002',
    display_name: 'Offshore Trust (SG002)',
    kind: 'corporate',
    country: 'SG',
    created_at: datetime('2026-03-21T14:00:00Z')
});

// PEP 关联交易
MATCH (from:Account {id: 'HK005'}), (to:Account {id: 'HK006'})
CREATE (from)-[:TRANSACTED {
    txn_id: 'txn-009',
    amount: 12000000,
    currency: 'HKD',
    occurred_at: datetime('2026-03-21T11:20:00Z'),
    case_id: 'case-demo-003',
    high_risk: true
}]->(to);

MATCH (from:Account {id: 'HK006'}), (to:Account {id: 'HK007'})
CREATE (from)-[:TRANSACTED {
    txn_id: 'txn-010',
    amount: 5000000,
    currency: 'HKD',
    occurred_at: datetime('2026-03-21T13:45:00Z'),
    case_id: 'case-demo-003'
}]->(to);

MATCH (from:Account {id: 'HK006'}), (to:Account {id: 'SG002'})
CREATE (from)-[:TRANSACTED {
    txn_id: 'txn-011',
    amount: 7000000,
    currency: 'HKD',
    occurred_at: datetime('2026-03-21T14:10:00Z'),
    case_id: 'case-demo-003',
    cross_border: true
}]->(to);

// 家族关联（推测）
MATCH (a:Account {id: 'HK005'}), (b:Account {id: 'HK007'})
CREATE (a)-[:RELATED_TO {
    relationship: 'family',
    confidence: 0.85,
    source: 'analysis'
}]->(b);

// 验证统计
MATCH (n) RETURN 'Total Nodes: ' + toString(count(n)) as result
UNION
MATCH ()-[r]->() RETURN 'Total Relationships: ' + toString(count(r)) as result;
CYPHER

    if [ $? -eq 0 ]; then
        log_success "Neo4j 种子数据注入完成"

        # 显示统计
        log_info "图数据统计："
        docker exec b221-neo4j cypher-shell -u neo4j -p dev-password -d neo4j \
            "MATCH (n) RETURN labels(n)[0] as Type, count(n) as Count ORDER BY Type;" 2>/dev/null | head -20
    else
        log_error "Neo4j 种子数据注入失败"
        return 1
    fi
}

# ============================================
# Redis 种子数据
# ============================================
seed_redis() {
    log_info "注入 Redis 种子数据..."

    if ! check_container "b221-redis"; then
        log_error "Redis 容器未运行，请先执行: docker-compose up -d redis"
        return 1
    fi

    # 等待容器就绪
    sleep 2

    # 清空现有数据（仅演示用途）
    log_warn "清空 Redis 数据库..."
    docker exec b221-redis redis-cli FLUSHDB >/dev/null

    # 注入演示数据
    log_info "注入会话和缓存数据..."

    # 模拟用户会话
    docker exec b221-redis redis-cli HSET "session:bank-hk-01:user:alice" \
        uid alice \
        tenant_id bank-hk-01 \
        roles "analyst,mlro" \
        exp $(date -u -v+1H +%s 2>/dev/null || date -u -d '+1 hour' +%s) \
        ip "192.168.1.100" >/dev/null

    docker exec b221-redis redis-cli EXPIRE "session:bank-hk-01:user:alice" 3600 >/dev/null

    docker exec b221-redis redis-cli HSET "session:bank-hk-01:user:bob" \
        uid bob \
        tenant_id bank-hk-01 \
        roles "mlro" \
        exp $(date -u -v+1H +%s 2>/dev/null || date -u -d '+1 hour' +%s) \
        ip "192.168.1.101" >/dev/null

    docker exec b221-redis redis-cli EXPIRE "session:bank-hk-01:user:bob" 3600 >/dev/null

    # 告警去重键
    docker exec b221-redis redis-cli SET "dedup:bank-hk-01:alert:al-001" "case-demo-001" EX 86400 >/dev/null
    docker exec b221-redis redis-cli SET "dedup:bank-hk-01:alert:al-002" "case-demo-002" EX 86400 >/dev/null
    docker exec b221-redis redis-cli SET "dedup:bank-hk-01:alert:al-003" "case-demo-003" EX 86400 >/dev/null

    # 案件摘要缓存
    docker exec b221-redis redis-cli SET "cache:bank-hk-01:case:case-demo-001" \
        '{"case_id":"case-demo-001","status":"closed","risk_score":85}' EX 300 >/dev/null

    docker exec b221-redis redis-cli SET "cache:bank-hk-01:case:case-demo-002" \
        '{"case_id":"case-demo-002","status":"open","risk_score":92}' EX 300 >/dev/null

    # API 限流计数器（模拟）
    local now=$(date +%s)
    docker exec b221-redis redis-cli ZADD "limiter:bank-hk-01:api:alice" $now "req-$RANDOM" >/dev/null

    log_success "Redis 种子数据注入完成"

    # 显示统计
    log_info "Redis 数据统计："
    local key_count=$(docker exec b221-redis redis-cli DBSIZE | grep -oE '[0-9]+')
    echo "  - Keys 总数: $key_count"
    echo "  - 会话数: $(docker exec b221-redis redis-cli KEYS 'session:*' | wc -l)"
    echo "  - 去重键数: $(docker exec b221-redis redis-cli KEYS 'dedup:*' | wc -l)"
    echo "  - 缓存数: $(docker exec b221-redis redis-cli KEYS 'cache:*' | wc -l)"
}

# ============================================
# Redpanda 种子数据
# ============================================
seed_redpanda() {
    log_info "初始化 Redpanda 主题..."

    if ! check_container "b221-redpanda"; then
        log_error "Redpanda 容器未运行，请先执行: docker-compose up -d redpanda"
        return 1
    fi

    # 等待容器就绪
    sleep 5

    # 创建主题
    log_info "创建 Kafka 主题..."
    docker exec b221-redpanda rpk topic create alerts.v1 \
        --partitions 3 \
        --replicas 1 2>/dev/null || log_warn "主题已存在"

    docker exec b221-redpanda rpk topic create case-events.v1 \
        --partitions 3 \
        --replicas 1 2>/dev/null || log_warn "主题已存在"

    # 推送演示告警消息
    log_info "推送演示告警消息..."

    cat <<'JSON' | docker exec -i b221-redpanda rpk topic produce alerts.v1 --key "al-demo-001"
{"alert_id":"al-demo-001","tenant_id":"bank-hk-01","type":"high_risk_transaction","amount":5000000,"currency":"HKD","account":"HK001","timestamp":"2026-03-22T10:00:00Z"}
JSON

    cat <<'JSON' | docker exec -i b221-redpanda rpk topic produce alerts.v1 --key "al-demo-002"
{"alert_id":"al-demo-002","tenant_id":"bank-hk-01","type":"cross_border_transfer","amount":7500000,"currency":"HKD","from_account":"HK004","to_account":"TH001","timestamp":"2026-03-22T11:30:00Z"}
JSON

    log_success "Redpanda 初始化完成"

    # 显示统计
    log_info "Kafka 主题统计："
    docker exec b221-redpanda rpk topic list 2>/dev/null | grep -E "(alerts|case-events)" || true
}

# ============================================
# 主流程
# ============================================
main() {
    echo ""
    echo "============================================"
    echo "  221b 全量种子数据注入脚本"
    echo "============================================"
    echo ""

    # 检查 Docker
    if ! command -v docker &> /dev/null; then
        log_error "Docker 未安装或未运行"
        exit 1
    fi

    # 切换到项目根目录
    cd "$PROJECT_ROOT"

    # 询问是否启动容器
    if ! check_container "b221-postgres" || \
       ! check_container "b221-neo4j" || \
       ! check_container "b221-redis" || \
       ! check_container "b221-redpanda"; then
        log_warn "部分容器未运行"
        read -p "是否启动所有容器？(y/n) " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            log_info "启动数据库容器..."
            cd deploy && docker-compose up -d
            cd "$PROJECT_ROOT"
            sleep 10
        else
            log_error "请手动启动容器: cd deploy && docker-compose up -d"
            exit 1
        fi
    fi

    # 执行各数据源注入
    local failed=0

    seed_postgres || failed=$((failed + 1))
    echo ""

    seed_neo4j || failed=$((failed + 1))
    echo ""

    seed_redis || failed=$((failed + 1))
    echo ""

    seed_redpanda || failed=$((failed + 1))
    echo ""

    # 总结
    echo "============================================"
    if [ $failed -eq 0 ]; then
        log_success "全部种子数据注入完成！"
        echo ""
        log_info "快速验证命令："
        echo "  PostgreSQL: docker exec b221-postgres psql -U b221 -d 221b -c 'SELECT case_id, state FROM cases;'"
        echo "  Neo4j:      open http://localhost:7474 (neo4j/dev-password)"
        echo "  Redis:      docker exec b221-redis redis-cli KEYS '*'"
        echo "  Redpanda:   docker exec b221-redpanda rpk topic list"
    else
        log_error "有 $failed 个数据源注入失败"
        exit 1
    fi
    echo "============================================"
    echo ""
}

# 执行主流程
main "$@"
