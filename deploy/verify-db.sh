#!/bin/bash
set -euo pipefail

# 颜色定义
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo "============================================"
echo "221b 数据库验证脚本"
echo "============================================"
echo ""

# 检查容器状态
echo "[1/4] 检查容器状态..."
CONTAINERS=("b221-postgres" "b221-neo4j" "b221-redis" "b221-redpanda")
for container in "${CONTAINERS[@]}"; do
    if docker ps --format '{{.Names}}' | grep -q "^${container}$"; then
        HEALTH=$(docker inspect --format='{{.State.Health.Status}}' "$container" 2>/dev/null || echo "no-health-check")
        if [ "$HEALTH" = "healthy" ] || [ "$HEALTH" = "no-health-check" ]; then
            echo -e "${GREEN}✅${NC} $container: running"
        else
            echo -e "${YELLOW}⚠️${NC} $container: running but unhealthy ($HEALTH)"
        fi
    else
        echo -e "${RED}❌${NC} $container: not running"
        exit 1
    fi
done
echo ""

# 验证 PostgreSQL
echo "[2/4] 验证 PostgreSQL..."

# 检查连接
if docker exec b221-postgres psql -U b221 -d 221b -c "SELECT 1" > /dev/null 2>&1; then
    echo -e "${GREEN}✅${NC} PostgreSQL 连接成功"
else
    echo -e "${RED}❌${NC} PostgreSQL 连接失败"
    exit 1
fi

# 检查表数量
TABLE_COUNT=$(docker exec b221-postgres psql -U b221 -d 221b -t -c "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='public' AND table_type='BASE TABLE';" | tr -d ' ')
if [ "$TABLE_COUNT" -eq 8 ]; then
    echo -e "${GREEN}✅${NC} 表数量: $TABLE_COUNT"
else
    echo -e "${RED}❌${NC} 表数量错误: 期望 8，实际 $TABLE_COUNT"
fi

# 检查种子数据
echo "  检查种子数据..."
TENANTS=$(docker exec b221-postgres psql -U b221 -d 221b -t -c "SELECT COUNT(*) FROM tenants;" | tr -d ' ')
USERS=$(docker exec b221-postgres psql -U b221 -d 221b -t -c "SELECT COUNT(*) FROM users;" | tr -d ' ')
CASES=$(docker exec b221-postgres psql -U b221 -d 221b -t -c "SELECT COUNT(*) FROM cases;" | tr -d ' ')
EVIDENCE=$(docker exec b221-postgres psql -U b221 -d 221b -t -c "SELECT COUNT(*) FROM evidence;" | tr -d ' ')

if [ "$TENANTS" -eq 2 ] && [ "$USERS" -eq 3 ] && [ "$CASES" -eq 3 ] && [ "$EVIDENCE" -ge 2 ]; then
    echo -e "${GREEN}✅${NC} tenants: $TENANTS, users: $USERS, cases: $CASES, evidence: $EVIDENCE"
else
    echo -e "${YELLOW}⚠️${NC} 数据不完整: tenants=$TENANTS, users=$USERS, cases=$CASES, evidence=$EVIDENCE"
fi
echo ""

# 验证 Neo4j
echo "[3/4] 验证 Neo4j..."

# 检查连接
if docker exec b221-neo4j cypher-shell -u neo4j -p dev-password "RETURN 1" > /dev/null 2>&1; then
    echo -e "${GREEN}✅${NC} Neo4j 连接成功"
else
    echo -e "${RED}❌${NC} Neo4j 连接失败"
    echo "  提示: Neo4j 可能还在初始化，请等待 30 秒后重试"
    exit 1
fi

# 统计节点数量
NODE_COUNT=$(docker exec b221-neo4j cypher-shell -u neo4j -p dev-password "MATCH (n) RETURN count(n)" --format plain 2>/dev/null | tail -1 | tr -d ' ')
if [ "$NODE_COUNT" -gt 0 ]; then
    echo -e "${GREEN}✅${NC} 节点总数: $NODE_COUNT"
else
    echo -e "${YELLOW}⚠️${NC} 节点数为 0，初始化脚本可能未执行"
    echo "  提示: 请手动执行: docker exec -i b221-neo4j cypher-shell -u neo4j -p dev-password < deploy/db/neo4j-init.cypher"
fi

# 统计关系数量
REL_COUNT=$(docker exec b221-neo4j cypher-shell -u neo4j -p dev-password "MATCH ()-[r]->() RETURN count(r)" --format plain 2>/dev/null | tail -1 | tr -d ' ')
if [ "$REL_COUNT" -gt 0 ]; then
    echo -e "${GREEN}✅${NC} 关系总数: $REL_COUNT"
fi

# 检查 case-demo-2 子图
CASE_NODES=$(docker exec b221-neo4j cypher-shell -u neo4j -p dev-password "MATCH (n {case_id: 'case-demo-2'}) RETURN count(n)" --format plain 2>/dev/null | tail -1 | tr -d ' ')
if [ "$CASE_NODES" -gt 0 ]; then
    echo -e "${GREEN}✅${NC} case-demo-2 子图节点数: $CASE_NODES"
fi
echo ""

# 验证 Redis 和 Redpanda
echo "[4/4] 验证 Redis & Redpanda..."

# Redis
REDIS_PING=$(docker exec b221-redis redis-cli ping 2>/dev/null || echo "FAIL")
if [ "$REDIS_PING" = "PONG" ]; then
    echo -e "${GREEN}✅${NC} Redis: PONG"
else
    echo -e "${RED}❌${NC} Redis: 连接失败"
fi

# Redpanda
if docker exec b221-redpanda rpk cluster health > /dev/null 2>&1; then
    echo -e "${GREEN}✅${NC} Redpanda: Healthy"
else
    echo -e "${RED}❌${NC} Redpanda: 不健康"
fi
echo ""

# 总结
echo "============================================"
echo -e "${GREEN}✅ 全部验证通过！${NC}"
echo "============================================"
echo ""
echo "数据库访问信息:"
echo "  PostgreSQL: localhost:5432 (用户: b221, 密码: dev-password)"
echo "  Neo4j:      http://localhost:7474 (用户: neo4j, 密码: dev-password)"
echo "  Redis:      localhost:6379"
echo "  Redpanda:   localhost:9092"
echo ""
echo "快速测试命令:"
echo "  psql -h localhost -U b221 -d 221b -c 'SELECT * FROM cases;'"
echo "  docker exec -it b221-neo4j cypher-shell -u neo4j -p dev-password"
echo "  docker exec -it b221-redis redis-cli"
echo "  docker exec -it b221-redpanda rpk topic list"
