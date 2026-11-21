#!/bin/bash
# 221b 数据库启动脚本

set -e

echo "==> 启动 221b 数据库容器..."
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/deploy

# 停止并清理旧容器
echo "1. 清理旧容器..."
docker-compose down -v 2>/dev/null || true

# 启动所有服务
echo "2. 启动容器..."
docker-compose up -d

# 等待容器健康检查
echo "3. 等待容器就绪 (30秒)..."
sleep 30

# 执行 Neo4j 初始化脚本
echo "4. 初始化 Neo4j 图数据..."
docker exec -i b221-neo4j cypher-shell -u neo4j -p dev-password < db/neo4j-init.cypher || echo "⚠️  Neo4j 初始化失败，可能需要手动执行"

# 运行验证脚本
echo "5. 验证数据库..."
./verify-db.sh

echo ""
echo "==> 数据库启动完成！"
echo ""
echo "访问地址:"
echo "  PostgreSQL: psql -h localhost -U b221 -d 221b"
echo "  Neo4j:      http://localhost:7474 (neo4j/dev-password)"
echo "  Redis:      redis-cli -h localhost"
echo "  Redpanda:   docker exec -it b221-redpanda rpk topic list"
