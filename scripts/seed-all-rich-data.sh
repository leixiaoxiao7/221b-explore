#!/bin/bash
set -euo pipefail

echo "=========================================="
echo "  221b 完整数据注入 - 一键执行"
echo "=========================================="
echo ""
echo "包含："
echo "  1. Business Database 富数据（30个案件，200+交易）"
echo "  2. Agent Database 富数据（13个会话，13个任务）"
echo "  3. SOP/MCP demo（case-hk-012 图 + sop_templates）— 见 seed-sop-demo.sh"
echo "  3. 为Kafka/RabbitMQ模拟准备数据"
echo ""

# 工作目录
PROJECT_ROOT="/Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore"
cd "$PROJECT_ROOT"

# 赋予执行权限
chmod +x scripts/seed-rich-data.sh
chmod +x scripts/seed-rich-agent-data.sh

# 执行Business DB注入
echo "=========================================="
echo "步骤 1/2: 注入Business Database"
echo "=========================================="
./scripts/seed-rich-data.sh

if [ $? -ne 0 ]; then
    echo "❌ Business Database 注入失败"
    exit 1
fi

echo ""
echo "✅ Business Database 注入成功"
echo ""

# 等待3秒
sleep 3

# 执行Agent DB注入
echo "=========================================="
echo "步骤 2/2: 注入Agent Database"
echo "=========================================="
./scripts/seed-rich-agent-data.sh

if [ $? -ne 0 ]; then
    echo "❌ Agent Database 注入失败"
    exit 1
fi

echo ""
echo "✅ Agent Database 注入成功"
echo ""

echo "=========================================="
echo "步骤 3/3: SOP/MCP demo 补丁"
echo "=========================================="
chmod +x scripts/seed-sop-demo.sh
./scripts/seed-sop-demo.sh || {
    echo "⚠️  SOP demo 种子未完成（需 Agent PG + 富案件数据）" >&2
}

# 最终汇总
echo "=========================================="
echo "  数据注入完成汇总"
echo "=========================================="
echo ""
echo "📊 Business Database:"
echo "  - 3个租户（香港、泰国、新加坡银行）"
echo "  - 12个用户（7个内部员工 + 5个外部客户）"
echo "  - 30个案件（不同状态分布）"
echo "  - ~40个告警"
echo "  - ~200笔交易"
echo "  - ~100条证据"
echo "  - ~150个图节点"
echo "  - ~100条图边"
echo "  - ~200条审计事件"
echo ""
echo "🤖 Agent Database:"
echo "  - 13个调查会话"
echo "  - 13个任务记录"
echo "  - 9个归并建议（5个待审核）"
echo "  - 13条对话历史"
echo "  - 3个图快照"
echo ""
echo "🔑 测试账号："
echo "  内部分析师："
echo "    - analyst_david (bank-hk-01)"
echo "    - analyst_emma (bank-hk-01)"
echo "    - analyst_grace (bank-th-01)"
echo "    - analyst_iris (bank-sg-01)"
echo ""
echo "  MLRO审批："
echo "    - mlro_frank (bank-hk-01)"
echo "    - mlro_henry (bank-th-01)"
echo "    - mlro_jack (bank-sg-01)"
echo ""
echo "  主管："
echo "    - supervisor_linda (跨租户)"
echo ""
echo "  外部客户："
echo "    - hk_client_alice (bank-hk-01)"
echo "    - th_client_somchai (bank-th-01)"
echo "    - sg_client_kumar (bank-sg-01)"
echo ""
echo "🔄 下一步操作："
echo "  1. 验证数据："
echo "     ./scripts/verify-business-db.sh"
echo "     ./scripts/verify-agent-db.sh"
echo ""
echo "  2. 连接数据库查询："
echo "     Business: docker exec -it b221-postgres psql -U b221 -d 221b"
echo "     Agent:    docker exec -it 221b-agent-postgres psql -U agent -d 221b_agent"
echo ""
echo "  3. 测试查询示例："
echo "     -- 查看分析师工作负载"
echo "     SELECT assigned_to, COUNT(*) FROM cases WHERE state IN ('running', 'waiting_human') GROUP BY assigned_to;"
echo ""
echo "     -- 查看待审核的归并建议"
echo "     SELECT suggestion_id, case_id, merged_display_name, confidence FROM entity_merge_suggestions WHERE review_status = 'pending';"
echo ""
echo "  4. Kafka模拟数据准备（下一个脚本）："
echo "     生成Kafka消息格式的Alert JSON"
echo ""
echo "  5. RabbitMQ模拟数据准备（下一个脚本）："
echo "     生成RabbitMQ任务队列消息"
echo ""
echo "=========================================="
echo "  全部完成！"
echo "=========================================="
