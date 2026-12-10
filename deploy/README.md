# 221b 数据库部署指南

> 完整的数据库开发环境，包含 PostgreSQL、Neo4j、Redis、Redpanda

---

## 📦 已创建的文件

```
221b-explore/deploy/
├── docker-compose.yaml          # 容器编排配置
├── start-db.sh                  # 一键启动脚本
├── verify-db.sh                 # 验证脚本
└── db/
    ├── schema.sql               # PostgreSQL Schema
    ├── seed.sql                 # 种子数据
    └── neo4j-init.cypher        # Neo4j 初始化
```

---

## 🚀 快速启动

### 方式 1: 使用启动脚本

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/deploy

# 给脚本添加执行权限
chmod +x start-db.sh verify-db.sh

# 启动数据库
./start-db.sh
```

### 方式 2: 手动启动

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/deploy

# 1. 启动容器
docker-compose up -d

# 2. 等待 30 秒让容器就绪
sleep 30

# 3. 初始化 Neo4j
docker exec -i b221-neo4j cypher-shell -u neo4j -p dev-password < db/neo4j-init.cypher

# 4. 验证
./verify-db.sh
```

---

## ✅ 验证成功标准

执行 `./verify-db.sh` 应该看到:

```
✅ b221-postgres: running
✅ b221-neo4j: running
✅ b221-redis: running
✅ b221-redpanda: running
✅ PostgreSQL 连接成功
✅ 表数量: 8
✅ tenants: 2, users: 3, cases: 3, evidence: 3
✅ Neo4j 连接成功
✅ 节点总数: 8
✅ 关系总数: 11
✅ Redis: PONG
✅ Redpanda: Healthy
```

---

## 🔍 数据库访问

### PostgreSQL

```bash
# 方式 1: Docker 内部
docker exec -it b221-postgres psql -U b221 -d 221b

# 方式 2: 本地客户端
psql -h localhost -U b221 -d 221b
# 密码: dev-password

# 查看所有表
\dt

# 查看案件数据
SELECT * FROM cases;

# 查看证据
SELECT case_id, kind, title, status FROM evidence;
```

### Neo4j

**浏览器访问**: http://localhost:7474

- 用户名: `neo4j`
- 密码: `dev-password`

**命令行**:

```bash
docker exec -it b221-neo4j cypher-shell -u neo4j -p dev-password

# 查看所有节点
MATCH (n) RETURN n LIMIT 25;

# 查看 case-demo-2 的图
MATCH (n {case_id: "case-demo-2"})
RETURN n;

# 查看资金路径
MATCH path = (from:Account {id: "acct-6222-1234"})-[:TRANSACTED*1..3]->(to)
RETURN path;
```

### Redis

```bash
# 连接 Redis
docker exec -it b221-redis redis-cli

# 测试
PING
INFO memory
```

### Redpanda (Kafka)

```bash
# 查看集群状态
docker exec -it b221-redpanda rpk cluster health

# 创建 topic
docker exec -it b221-redpanda rpk topic create alerts.v1

# 列出 topics
docker exec -it b221-redpanda rpk topic list
```

---

## 📊 数据库结构

### PostgreSQL (8 张表)

1. **tenants** - 租户表 (2 条测试数据)
2. **users** - 用户表 (3 条测试数据)
3. **cases** - 案件表 (3 条测试数据)
4. **alert_dedup** - 告警去重表
5. **evidence** - 证据表 (3 条测试数据)
6. **reviews** - 审核表
7. **investigation_actions** - 调查动作记录表
8. **audit_events** - 审计表 (分区表)

### Neo4j 图数据

**节点类型**:
- Subject (主体：人/公司)
- Account (账户)
- Event (交易事件)
- Case (案件)

**关系类型**:
- OWNS (拥有)
- TRANSACTED (转账)
- LAYER (分层路径)
- BELONGS_TO (属于案件)

**示例图**: case-demo-2 包含 1 个主体、3 个账户、2 笔交易

---

## 🧪 测试数据

### 租户
- `bank-hk-01` - 香港银行 A (enterprise)
- `bank-th-01` - 泰国银行 B (standard)

### 用户
- `alice` - 分析师 + MLRO (bank-hk-01)
- `bob` - MLRO (bank-hk-01)
- `charlie` - 分析师 (bank-th-01)

### 案件
- `case-demo-1` - pending (2 天前创建)
- `case-demo-2` - investigating (1 天前创建，分配给 alice)
- `case-demo-3` - waiting_human (12 小时前创建)

### case-demo-2 的完整数据链
1. 主体: 张伟 (PEP)
2. 账户: acct-6222-1234 → acct-8888-5678 → acct-9999-0000
3. 交易: HKD 50,000 → USD 6,500 (疑似分层)
4. 证据: PEP 命中 + 诉讼记录 + 资金路径
5. 审核: alice 提交审核，要求补充材料

---

## 🛠️ 常用操作

### 停止所有容器

```bash
cd deploy
docker-compose down
```

### 停止并删除数据卷

```bash
docker-compose down -v
```

### 重启单个服务

```bash
docker-compose restart postgres
docker-compose restart neo4j
```

若 Neo4j 在 Docker Desktop 里显示 **Exited (1)** 且日志含 `Neo4j is already running`，不要用「播放」反复启停同一容器，请强制重建：

```bash
cd deploy && docker compose up -d --force-recreate neo4j
```

### 查看日志

```bash
# 所有服务
docker-compose logs -f

# 单个服务
docker-compose logs -f postgres
docker-compose logs -f neo4j
```

### 重新初始化数据

```bash
# 1. 停止并清理
docker-compose down -v

# 2. 重新启动
docker-compose up -d

# 3. 等待就绪
sleep 30

# 4. Neo4j 手动初始化
docker exec -i b221-neo4j cypher-shell -u neo4j -p dev-password < db/neo4j-init.cypher
```

---

## ⚠️ 故障排查

### PostgreSQL 初始化失败

**症状**: 表未创建或种子数据缺失

**解决**:
```bash
# 查看日志
docker logs b221-postgres

# 手动执行 SQL
docker exec -i b221-postgres psql -U b221 -d 221b < db/schema.sql
docker exec -i b221-postgres psql -U b221 -d 221b < db/seed.sql
```

### Neo4j 初始化脚本未执行

**症状**: 节点数为 0

**解决**:
```bash
# 手动执行
docker exec -i b221-neo4j cypher-shell -u neo4j -p dev-password < db/neo4j-init.cypher

# 或进入容器执行
docker exec -it b221-neo4j cypher-shell -u neo4j -p dev-password
# 然后逐行粘贴 Cypher 语句
```

### 端口冲突

**症状**: `bind: address already in use`

**解决**:
```bash
# 查看占用端口的进程
lsof -i :5432
lsof -i :7474
lsof -i :6379
lsof -i :9092

# 停止本地服务
brew services stop postgresql
brew services stop redis

# 或修改 docker-compose.yaml 端口映射
```

### Redpanda 启动失败

**症状**: 容器反复重启

**解决**:
```bash
# 检查 Docker 内存配置
# Docker Desktop -> Preferences -> Resources -> Memory >= 4GB

# 或减少 Redpanda 内存配置
# 编辑 docker-compose.yaml: --memory 512M
```

---

## 📝 下一步

数据库启动成功后，可以继续:

1. **Go 后端开发** (`221b-go/`)
   - 连接数据库
   - 实现 M3-M5 功能

2. **Python Agent** (`221b-ai-agent/`)
   - 配置数据库连接
   - 实现 LangGraph 工作流

3. **前端开发** (`221b-web/`)
   - 配置 API 地址
   - 实时事件流展示

---

## 🔗 参考文档

- [数据库方案.md](../../221b/数据库方案.md) - 完整设计文档
- [24小时开发方案.md](../../221b/24小时开发方案.md) - 开发计划
- Docker Compose 官方文档
- PostgreSQL 14 文档
- Neo4j 5.15 文档

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>
