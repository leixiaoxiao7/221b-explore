.PHONY: help start-business start-agent start-all stop-all status verify test-agent seed-sop-demo agent-demo clean

# 默认显示帮助
help:
	@echo "221b 项目 - 快速命令"
	@echo ""
	@echo "使用方法:"
	@echo "  make start-business    启动 Business PG、Neo4j、Redis（Demo 不启 Kafka / RabbitMQ）"
	@echo "  make start-agent       启动 Agent Database (PG :5433)"
	@echo "  make start-all         启动所有数据库"
	@echo "  make seed-data         注入种子数据（Business DB）"
	@echo "  make seed-sop-demo     SOP/MCP demo（case-hk-012 图 + Agent sop_templates）"
	@echo "  make status            查看容器状态"
	@echo "  make verify            验证数据库"
	@echo "  make test-agent        测试 Agent 端到端"
	@echo "  make stop-all          停止所有容器"
	@echo "  make clean             清理容器和数据卷"
	@echo ""
	@echo "快速开始:"
	@echo "  1. make start-all"
	@echo "  2. make seed-data"
	@echo "  3. make status"

# 启动 Business Database
start-business:
	@echo "启动 Business Database (PG :5432, Neo4j :7474, Redis :6379)..."
	cd deploy && docker compose up -d postgres neo4j redis
	@echo "等待健康检查..."
	@sleep 10
	@make status

# 启动 Agent Database
start-agent:
	@echo "启动 Agent Database (PG :5433)..."
	cd 221b-ai-agent/deploy && docker-compose -f docker-compose-agent.yaml up -d
	@echo "等待健康检查..."
	@sleep 10
	@make status

# 启动所有数据库
start-all: start-business start-agent
	@./scripts/seed-redis-cache.sh
	@echo ""
	@echo "✅ 所有数据库已启动"
	@echo ""
	@echo "下一步:"
	@echo "  make seed-data    # 注入种子数据"
	@echo "  make verify       # 验证数据库"

# 注入种子数据
seed-data:
	@echo "注入 Business Database 种子数据..."
	@./scripts/seed-full-data.sh

# SOP 四步 demo：需先 make start-all 且已 ./scripts/seed-rich-data.sh
seed-sop-demo:
	@chmod +x ./scripts/seed-sop-demo.sh
	@./scripts/seed-sop-demo.sh

agent-demo:
	@chmod +x ./scripts/start-agent-demo.sh
	@./scripts/start-agent-demo.sh

# 查看容器状态
status:
	@echo "容器状态:"
	@docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}" | grep 221b || echo "无运行中的容器"

# 验证数据库
verify:
	@echo "验证 Business DB (PostgreSQL :5432)..."
	@docker exec b221-postgres psql -U b221 -d 221b -c "SELECT 'Cases: ' || COUNT(*) FROM cases;" 2>/dev/null || echo "  ❌ PostgreSQL 未运行"
	@echo ""
	@echo "验证 Agent DB (PostgreSQL :5433)..."
	@docker exec 221b-agent-postgres psql -U agent -d 221b_agent -c "SELECT 'Tables: ' || COUNT(*) FROM information_schema.tables WHERE table_schema='public';" 2>/dev/null || echo "  ❌ Agent PostgreSQL 未运行"
	@echo ""
	@echo "验证 Neo4j (:7474)..."
	@docker exec b221-neo4j cypher-shell -u neo4j -p dev-password -d neo4j "MATCH (n) RETURN 'Nodes: ' + toString(count(n))" 2>/dev/null || echo "  ❌ Neo4j 未运行"
	@echo ""
	@echo "验证 Redis (:6379)..."
	@docker exec b221-redis redis-cli PING 2>/dev/null || echo "  ❌ Redis 未运行"

# 测试 Agent
test-agent:
	@echo "测试 Agent 端到端流程..."
	@echo ""
	@echo "1. 检查 Go 后端 (http://localhost:8000)"
	@curl -s http://localhost:8000/health || echo "  ❌ Go 后端未运行"
	@echo ""
	@echo "2. 检查 Agent (http://localhost:7000)"
	@curl -s http://localhost:7000/health || echo "  ❌ Agent 未运行"
	@echo ""
	@echo "3. 触发调查..."
	@curl -X POST http://localhost:7000/investigate \
	  -H "Content-Type: application/json" \
	  -d '{"case_id": "case-demo-002", "analyst_uid": "alice"}' \
	  2>/dev/null || echo "  ❌ 调查失败"

# 停止所有容器
stop-all:
	@echo "停止所有容器..."
	@cd deploy && docker-compose down
	@cd 221b-ai-agent/deploy && docker-compose -f docker-compose-agent.yaml down
	@echo "✅ 已停止"

# 清理容器和数据卷
clean:
	@echo "⚠️  清理所有容器和数据卷（数据将丢失）"
	@read -p "确认清理？[y/N] " -n 1 -r; \
	echo; \
	if [[ $$REPLY =~ ^[Yy]$$ ]]; then \
		cd deploy && docker-compose down -v; \
		cd ../221b-ai-agent/deploy && docker-compose -f docker-compose-agent.yaml down -v; \
		echo "✅ 已清理"; \
	else \
		echo "取消清理"; \
	fi

# 显示数据库连接信息
info:
	@echo "数据库连接信息:"
	@echo ""
	@echo "Business Database:"
	@echo "  PostgreSQL: postgresql://b221:dev-password@localhost:5432/221b"
	@echo "  Neo4j:      bolt://localhost:7687 (neo4j/dev-password)"
	@echo "  Redis DB 0: redis://localhost:6379/0  (case/evidence/role/lock)"
	@echo "  Redis DB 1: redis://localhost:6379/1  (task/session)"
	@echo ""
	@echo "Agent Database:"
	@echo "  PostgreSQL: postgresql://agent:agent-password@localhost:5433/221b_agent"
	@echo ""
	@echo "服务端口:"
	@echo "  Go Backend:  http://localhost:8000"
	@echo "  Agent:       http://localhost:7000"
	@echo "  Neo4j UI:    http://localhost:7474"

# 开发模式（启动所有服务）
dev: start-all seed-data
	@echo ""
	@echo "开发环境已就绪！"
	@echo ""
	@echo "启动后端服务:"
	@echo "  cd 221b-go && go run ./cmd/b221 -conf ./configs"
	@echo ""
	@echo "启动 Agent:"
	@echo "  cd 221b-ai-agent && source venv/bin/activate && uvicorn server:app --port 7000"
	@echo ""
	@make info

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
