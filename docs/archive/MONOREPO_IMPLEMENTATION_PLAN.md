# 221b-explore 多仓库方案

不实施。本文只定边界。目录名保持 `221b-explore`、`221b-go`、`221b-web`、`221b-ai-agent`，不改成 `backend` / `agent` / `web` / `221b-platform`。

## 技术结论

可以，但 GitHub Project 和 Git 仓库不是同一种东西。

GitHub Project 是看板。它能把多个 repository 的 issue 和 PR 放在一起，不能存放 `docker-compose.yaml`、`Makefile` 或源码。所以「剩下的文件也放进这个 Project」做不到；那些文件要放进一个 repository，再把这个 repository 链到同一个 Project。

采用四仓库加一个 Project，不用 monorepo，也不用 submodule。

| GitHub 对象 | 名字 | 里面有什么 |
|---|---|---|
| Project | `221b-explore` | 只链下面四个 repository，不存文件 |
| Repository | `leixiaoxiao7/221b-explore` | 剩下的公共文件：README、Makefile、docker-compose、docs、infra、scripts、deploy |
| Repository | `leixiaoxiao7/221b-go` | 只有 Go module。`go.mod` 在这个仓库的根目录 |
| Repository | `leixiaoxiao7/221b-web` | 只有 Vue 3 前端 |
| Repository | `leixiaoxiao7/221b-ai-agent` | 只有 Python Agent |

本地仍然是现在这棵目录。三个代码目录各自有 `.git`，根目录的 `.git` 只跟踪公共文件，并用 `.gitignore` 排除这三个目录。这样在子目录里 `git pull` 不会带上另外两个项目，在根目录 `git pull` 也只更新 compose 和文档。

不采用「一个仓库装下全部源码」的 monorepo。那样一次 clone 能拿到全套代码，但三个子项目不能再分开 pull，也就是已经否掉的做法。一次 clone 全套的需求改由 `221b-explore` 仓库里的脚本完成：先克隆公共仓库，再把三个代码仓库克隆进同名子目录。

2026-11-21 曾把整棵目录推进 `leixiaoxiao7/221b-go`。该远程已整库删除。本地根目录现有的 `.git` 仍是那次合并出来的历史，以后不能推到任何一个远程。

## 目标架构

```
221b-explore/                    # 仓库 leixiaoxiao7/221b-explore，只跟踪公共文件
├── .git/                        # 不跟踪下面三个代码目录
├── .gitignore                   # 含 /221b-go/ /221b-web/ /221b-ai-agent/
├── README.md                    # 项目总览 + 架构图
├── docker-compose.yaml          # 统一启动全栈
├── Makefile                     # 统一的构建命令
│
├── 221b-go/                     # Go 后端 (保持原名)
│   ├── api/
│   ├── cmd/
│   ├── internal/
│   ├── configs/
│   ├── go.mod
│   ├── Makefile
│   ├── CLAUDE.md
│   └── README.md
│
├── 221b-ai-agent/               # Python Agent (保持原名)
│   ├── agent.py
│   ├── pyproject.toml
│   ├── requirements.txt
│   ├── tools/                   # MCP tools
│   ├── tests/
│   └── README.md
│
├── 221b-web/                    # Vue 3 前端，独立仓库，目录名不变
│   ├── src/
│   ├── public/
│   ├── package.json
│   ├── vite.config.js
│   └── README.md
│
├── infra/                       # 基础设施配置
│   ├── docker/
│   │   ├── postgres.Dockerfile
│   │   ├── neo4j.Dockerfile
│   │   └── redis.Dockerfile
│   ├── k8s/                     # Kubernetes 配置
│   │   ├── backend.yaml
│   │   ├── agent.yaml
│   │   └── web.yaml
│   └── db/
│       ├── postgres-schema.sql
│       ├── postgres-seed.sql
│       └── neo4j-init.cypher
│
├── docs/                        # 统一文档
│   ├── architecture.md
│   ├── api-spec.md
│   ├── development-guide.md
│   └── interview-demo.md
│
└── scripts/                     # 统一脚本
    ├── setup.sh                 # 一键安装依赖
    ├── demo.sh                  # 完整 demo 演示
    ├── test-all.sh              # 跨项目集成测试
    └── init-db.sh               # 初始化数据库
```

---

## 实施步骤

### 阶段 1: 四个仓库，而不是一个

不要把三个代码目录 `git add` 进根仓库。不要删除子目录里的 `.git`。不要把现有根目录历史推上去。

当前错误状态：`221b-explore/.git` 是合并后的历史，`221b-go/.git` 已不在。Go 代码的原始提交仍在这份历史里：`3264fa2`（文件在该提交的仓库根目录）。实施时从 `3264fa2` 另建 `221b-go` 仓库；根目录另起一份只含公共文件的历史，作为 `221b-explore` 仓库。这两件事本轮不做。

#### 1.1 从原始提交恢复 221b-go 自己的仓库

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares
git clone /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore /tmp/221b-go-restore
cd /tmp/221b-go-restore
git checkout -B main 3264fa2
# 此时 go.mod、cmd/、internal/ 在仓库根目录。远程 221b-go 只接受这棵树。
```

若 monorepo 提交里还有要留下的 Go 改动（例如 `221b-go/internal/server/http.go`），在恢复仓库里按文件拷回来，不要把 `221b-web/`、`221b-ai-agent/`、`infra/` 拷进去。

#### 1.2 确认另外两个目录还没有自己的 .git

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore
test ! -d 221b-web/.git && echo "221b-web 需要新建仓库"
test ! -d 221b-ai-agent/.git && echo "221b-ai-agent 需要新建仓库"
```

---

### 阶段 2: 创建统一配置文件

#### 2.1 创建根目录 .gitignore

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore

cat > .gitignore << 'EOF'
# === Monorepo .gitignore ===

# ============ Go (221b-go) ============
221b-go/**/*.pb.go
221b-go/**/*_grpc.pb.go
221b-go/**/*_http.pb.go
221b-go/wire_gen.go
221b-go/testdata/*.db
221b-go/testdata/tmp/

# Go build artifacts
221b-go/bin/
221b-go/tmp/

# ============ Python (221b-ai-agent) ============
221b-ai-agent/__pycache__/
221b-ai-agent/.pytest_cache/
221b-ai-agent/.venv/
221b-ai-agent/venv/
221b-ai-agent/*.pyc
221b-ai-agent/.coverage
221b-ai-agent/htmlcov/

# ============ Node.js (221b-web) ============
221b-web/node_modules/
221b-web/dist/
221b-web/.vite/
221b-web/build/

# ============ Docker & Runtime ============
*.log
docker-compose.override.yaml
.env.local

# ============ IDE ============
.vscode/
.idea/
*.swp
*.swo

# ============ OS ============
.DS_Store
Thumbs.db

# ============ Secrets ============
*.pem
*.key
*.crt
.env
credentials.json
secrets/
EOF

echo "✅ Created root .gitignore"
```

#### 2.2 创建 docker-compose.yaml

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore

cat > docker-compose.yaml << 'EOF'
version: '3.8'

services:
  # ==================== 数据库集群 ====================
  postgres:
    image: postgres:16-alpine
    container_name: 221b-postgres
    environment:
      POSTGRES_DB: b221
      POSTGRES_USER: b221
      POSTGRES_PASSWORD: dev-password
      POSTGRES_INITDB_ARGS: "--encoding=UTF8 --locale=C"
    ports:
      - "5432:5432"
    volumes:
      - postgres-data:/var/lib/postgresql/data
      - ./infra/db/postgres-schema.sql:/docker-entrypoint-initdb.d/01-schema.sql
      - ./infra/db/postgres-seed.sql:/docker-entrypoint-initdb.d/02-seed.sql
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U b221"]
      interval: 5s
      timeout: 3s
      retries: 5

  neo4j:
    image: neo4j:5.13-community
    container_name: 221b-neo4j
    environment:
      NEO4J_AUTH: neo4j/dev-password
      NEO4J_dbms_memory_heap_max__size: 512M
      NEO4J_dbms_memory_pagecache_size: 256M
    ports:
      - "7474:7474"  # HTTP
      - "7687:7687"  # Bolt
    volumes:
      - neo4j-data:/data
      - ./infra/db/neo4j-init.cypher:/docker-entrypoint-initdb.d/init.cypher
    healthcheck:
      test: ["CMD-SHELL", "cypher-shell -u neo4j -p dev-password 'RETURN 1'"]
      interval: 10s
      timeout: 5s
      retries: 5

  redis:
    image: redis:7-alpine
    container_name: 221b-redis
    ports:
      - "6379:6379"
    volumes:
      - redis-data:/data
    healthcheck:
      test: ["CMD", "redis-cli", "ping"]
      interval: 5s
      timeout: 3s
      retries: 5

  redpanda:
    image: redpandadata/redpanda:v23.2.18
    container_name: 221b-redpanda
    command:
      - redpanda
      - start
      - --smp 1
      - --memory 512M
      - --overprovisioned
      - --node-id 0
      - --kafka-addr PLAINTEXT://0.0.0.0:29092,OUTSIDE://0.0.0.0:9092
      - --advertise-kafka-addr PLAINTEXT://redpanda:29092,OUTSIDE://localhost:9092
    ports:
      - "9092:9092"   # Kafka
      - "8081:8081"   # Schema Registry
      - "9644:9644"   # Admin API
    volumes:
      - redpanda-data:/var/lib/redpanda/data
    healthcheck:
      test: ["CMD-SHELL", "rpk cluster health"]
      interval: 10s
      timeout: 5s
      retries: 5

  # ==================== 应用服务 ====================
  backend:
    build:
      context: ./221b-go
      dockerfile: Dockerfile
    container_name: 221b-backend
    environment:
      DATABASE_DSN: "postgres://b221:dev-password@postgres:5432/b221?sslmode=disable"
      NEO4J_URI: "bolt://neo4j:7687"
      NEO4J_USER: neo4j
      NEO4J_PASSWORD: dev-password
      REDIS_ADDR: "redis:6379"
      KAFKA_BROKERS: "redpanda:29092"
      B221_DEV_JWT_SECRET: "dev-only-change-me"
    ports:
      - "8000:8000"  # HTTP
      - "9000:9000"  # gRPC
    depends_on:
      postgres:
        condition: service_healthy
      neo4j:
        condition: service_healthy
      redis:
        condition: service_healthy
      redpanda:
        condition: service_healthy
    volumes:
      - ./221b-go:/app
    command: ["/app/bin/b221", "-conf", "/app/configs"]

  agent:
    build:
      context: ./221b-ai-agent
      dockerfile: Dockerfile
    container_name: 221b-agent
    environment:
      BACKEND_URL: "http://backend:8000"
      ANTHROPIC_API_KEY: "${ANTHROPIC_API_KEY}"
    ports:
      - "7000:7000"
    depends_on:
      - backend
    volumes:
      - ./221b-ai-agent:/app

  web:
    build:
      context: ./221b-web
      dockerfile: Dockerfile
    container_name: 221b-web
    environment:
      VITE_API_URL: "http://localhost:8000"
    ports:
      - "5173:80"
    depends_on:
      - backend

volumes:
  postgres-data:
  neo4j-data:
  redis-data:
  redpanda-data:
EOF

echo "✅ Created docker-compose.yaml"
```

#### 2.3 创建根目录 Makefile

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore

cat > Makefile << 'EOF'
.PHONY: all setup test demo clean help

# ==================== 主命令 ====================

all: setup test
	@echo "✅ All checks passed"

help:
	@echo "221b-explore Monorepo Commands:"
	@echo ""
	@echo "  make setup       - Install all dependencies"
	@echo "  make test        - Run all tests"
	@echo "  make demo        - Start full stack demo"
	@echo "  make clean       - Clean all artifacts"
	@echo "  make db-up       - Start databases only"
	@echo "  make db-down     - Stop databases"
	@echo "  make backend     - Start backend only"
	@echo "  make agent       - Start agent only"
	@echo "  make web         - Start web only"

# ==================== Setup ====================

setup: setup-backend setup-agent setup-web
	@echo "✅ All dependencies installed"

setup-backend:
	@echo "==> Setting up backend (Go)..."
	cd 221b-go && go mod download
	cd 221b-go && make config || true
	cd 221b-go && make api || true

setup-agent:
	@echo "==> Setting up agent (Python)..."
	cd 221b-ai-agent && python3 -m venv .venv
	cd 221b-ai-agent && .venv/bin/pip install -r requirements.txt

setup-web:
	@echo "==> Setting up web (Node.js)..."
	cd 221b-web && npm install

# ==================== Testing ====================

test: test-backend test-agent test-web
	@echo "✅ All tests passed"

test-backend:
	@echo "==> Testing backend..."
	cd 221b-go && go test -race ./...

test-agent:
	@echo "==> Testing agent..."
	cd 221b-ai-agent && .venv/bin/pytest

test-web:
	@echo "==> Testing web..."
	cd 221b-web && npm run test

# ==================== Database ====================

db-up:
	@echo "==> Starting databases..."
	docker-compose up -d postgres neo4j redis redpanda
	@echo "Waiting for databases to be healthy..."
	@sleep 10
	@echo "✅ Databases ready"

db-down:
	docker-compose down postgres neo4j redis redpanda

db-reset:
	@echo "==> Resetting databases..."
	docker-compose down -v postgres neo4j redis redpanda
	docker-compose up -d postgres neo4j redis redpanda
	@sleep 15
	@echo "✅ Databases reset"

# ==================== Services ====================

backend: db-up
	@echo "==> Starting backend..."
	cd 221b-go && go run ./cmd/b221 -conf ./configs

agent:
	@echo "==> Starting agent..."
	cd 221b-ai-agent && .venv/bin/uvicorn agent:app --host 0.0.0.0 --port 7000 --reload

web:
	@echo "==> Starting web..."
	cd 221b-web && npm run dev

# ==================== Demo ====================

demo:
	@echo "==> Starting full stack demo..."
	docker-compose up -d
	@echo ""
	@echo "✅ Full stack running:"
	@echo "   Backend:  http://localhost:8000"
	@echo "   Agent:    http://localhost:7000"
	@echo "   Web:      http://localhost:5173"
	@echo "   Neo4j:    http://localhost:7474"
	@echo ""
	@echo "Run './scripts/demo.sh' for full demo scenario"

demo-down:
	docker-compose down

# ==================== Cleanup ====================

clean: clean-backend clean-agent clean-web
	@echo "✅ All artifacts cleaned"

clean-backend:
	@echo "==> Cleaning backend..."
	cd 221b-go && rm -rf testdata/*.db testdata/tmp
	cd 221b-go && go clean

clean-agent:
	@echo "==> Cleaning agent..."
	cd 221b-ai-agent && rm -rf __pycache__ .pytest_cache htmlcov .coverage

clean-web:
	@echo "==> Cleaning web..."
	cd 221b-web && rm -rf dist build

clean-all: clean
	@echo "==> Cleaning docker volumes..."
	docker-compose down -v
	@echo "✅ All data cleaned"
EOF

echo "✅ Created root Makefile"
```

#### 2.4 创建根目录 README.md

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore

cat > README.md << 'EOF'
# 221b-explore - AML Investigation Platform

香港 RegTech 公司 221b 的 AI 驱动反洗钱调查平台 Demo。

## 架构

```
┌─────────────────────────────────────────────┐
│         数据库集群 (Go 独占)                 │
├──────────┬──────────┬──────────┬────────────┤
│PostgreSQL│  Neo4j   │  Redis   │  Redpanda  │
│  (OLTP)  │ (Graph)  │ (Cache)  │  (Stream)  │
└──────────┴──────────┴──────────┴────────────┘
     ▲          ▲         ▲          ▲
     └──────────┴─────────┴──────────┘
                   │
          ┌────────┴────────┐
          │   221b-go       │  Go + Kratos v3
          │   (Backend)     │  HTTP/gRPC API
          └────────┬────┬───┘
                   │    │
        ┌──────────┘    └──────────┐
        ▼                           ▼
┌───────────────┐          ┌───────────────┐
│ 221b-ai-agent │          │   221b-web    │
│   (Python)    │◄────────►│    (React)    │
│  MCP Tools    │   API    │  Vite + UI    │
└───────────────┘          └───────────────┘
```

## 技术栈

| 组件 | 技术 | 说明 |
|-----|------|------|
| **Backend** | Go 1.22 + Kratos v3 | 微服务框架,支持 HTTP/gRPC |
| **Agent** | Python 3.11 + LangGraph | AI Agent 编排 |
| **Web** | React 18 + Vite | 前端 SPA |
| **OLTP** | PostgreSQL 16 | 关系数据库 |
| **Graph** | Neo4j 5.13 | 图数据库 (资金链路) |
| **Cache** | Redis 7 | 缓存 + Session |
| **Stream** | Redpanda | Kafka 兼容消息队列 |

## 快速开始

### 1. 安装依赖

```bash
make setup
```

这会安装:
- Go 依赖 (`go mod download`)
- Python 依赖 (创建 venv + `pip install`)
- Node.js 依赖 (`npm install`)

### 2. 启动完整 Demo

```bash
make demo
```

这会启动:
- 所有数据库 (PostgreSQL, Neo4j, Redis, Redpanda)
- 后端服务 (`:8000` HTTP, `:9000` gRPC)
- Agent 服务 (`:7000`)
- Web 前端 (`:5173`)

访问:
- 🌐 **Web UI**: http://localhost:5173
- 🔧 **Backend API**: http://localhost:8000
- 🤖 **Agent API**: http://localhost:7000
- 📊 **Neo4j Browser**: http://localhost:7474 (neo4j / dev-password)

### 3. 运行测试

```bash
make test
```

### 4. 停止服务

```bash
make demo-down
```

---

## 开发指南

### 单独启动某个服务

```bash
# 仅启动数据库
make db-up

# 启动后端 (需要数据库先启动)
make backend

# 启动 Agent
make agent

# 启动 Web
make web
```

### 目录结构

```
221b-explore/
├── 221b-go/              # Go 后端
│   ├── api/              # Proto 定义
│   ├── cmd/              # 可执行文件入口
│   ├── internal/         # 内部代码 (service/biz/data)
│   ├── configs/          # 配置文件
│   └── CLAUDE.md         # 开发规范
│
├── 221b-ai-agent/        # Python Agent
│   ├── agent.py          # Agent 主逻辑
│   ├── tools/            # MCP Tools
│   └── tests/
│
├── 221b-web/             # React 前端
│   ├── src/
│   ├── public/
│   └── vite.config.js
│
├── infra/                # 基础设施配置
│   ├── docker/           # Dockerfiles
│   ├── k8s/              # Kubernetes YAML
│   └── db/               # 数据库初始化脚本
│
├── docs/                 # 文档
│   ├── architecture.md
│   └── api-spec.md
│
└── scripts/              # 脚本
    ├── setup.sh
    └── demo.sh
```

### 子项目说明

#### [221b-go](./221b-go/README.md)

Go 后端,提供:
- 立案 API (`POST /v1/cases/ingest`)
- 资金追踪 API (`POST /v1/cases/{id}/trace`)
- JWT 认证 (开发用 `./cmd/devtoken`)

详见: [221b-go/README.md](./221b-go/README.md)

#### [221b-ai-agent](./221b-ai-agent/README.md)

Python Agent,提供:
- MCP Tools (调用后端 API)
- LangGraph 编排
- Claude API 集成

详见: [221b-ai-agent/README.md](./221b-ai-agent/README.md)

#### [221b-web](./221b-web/README.md)

React 前端,提供:
- 案件列表
- 资金链路图 (Sigma.js)
- Agent 对话界面

详见: [221b-web/README.md](./221b-web/README.md)

---

## 面试材料

### Demo 流程

1. **启动全栈**: `make demo` (30 秒)
2. **立案**: 通过 API 提交可疑交易
3. **资金追踪**: 调用追踪 API,展示图谱
4. **Agent 分析**: Agent 自动调用 MCP Tools 分析

详见: [docs/interview-demo.md](./docs/interview-demo.md)

### 架构亮点

- ✅ **Monorepo 管理**: 一个命令启动全栈
- ✅ **微服务架构**: Kratos v3 + 清晰分层 (service/biz/data)
- ✅ **AI Agent**: LangGraph + MCP Tools
- ✅ **图数据库**: Neo4j 资金链路追踪
- ✅ **流式处理**: Redpanda (Kafka 兼容)

---

## 开发规范

### Go 后端

详见 [221b-go/CLAUDE.md](./221b-go/CLAUDE.md):
- 严格的三层架构 (service/biz/data)
- DTO/DO/PO 转换规范
- Wire 依赖注入

### Git 提交

使用 Conventional Commits:
```bash
git commit -m "feat(backend): add trace API"
git commit -m "fix(agent): handle timeout error"
git commit -m "docs: update architecture diagram"
```

### 测试

每个子项目必须通过测试:
```bash
make test-backend
make test-agent
make test-web
```

---

## 常见问题

### Q: 如何重置数据库?

```bash
make db-reset
```

### Q: 如何查看日志?

```bash
docker-compose logs -f backend
docker-compose logs -f agent
```

### Q: 如何修改配置?

- **Backend**: 编辑 `221b-go/configs/config.yaml`
- **Agent**: 编辑 `221b-ai-agent/.env`
- **Web**: 编辑 `221b-web/.env.local`

---

## License

MIT

## 原始仓库

- **221b-go**: 原始开发仓库 (已迁移到此 monorepo)

---

**Generated**: 2026-11-21  
**Maintained by**: 221b Team
EOF

echo "✅ Created root README.md"
```

---

### 阶段 3: 创建基础设施配置

#### 3.1 创建 infra 目录结构

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore

mkdir -p infra/db
mkdir -p infra/docker
mkdir -p infra/k8s

echo "✅ Created infra directories"
```

#### 3.2 创建数据库初始化脚本

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore

cat > infra/db/postgres-schema.sql << 'EOF'
-- 221b PostgreSQL Schema

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

CREATE TABLE cases (
    case_id VARCHAR(64) PRIMARY KEY,
    tenant_id VARCHAR(64) NOT NULL,
    case_key VARCHAR(128) NOT NULL,
    status VARCHAR(32) NOT NULL DEFAULT 'open',
    created_at TIMESTAMP NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMP NOT NULL DEFAULT NOW(),
    UNIQUE(tenant_id, case_key)
);

CREATE INDEX idx_cases_tenant ON cases(tenant_id);
CREATE INDEX idx_cases_status ON cases(status);

CREATE TABLE transactions (
    txn_id VARCHAR(64) PRIMARY KEY,
    case_id VARCHAR(64) REFERENCES cases(case_id),
    from_account VARCHAR(128) NOT NULL,
    to_account VARCHAR(128) NOT NULL,
    amount_minor BIGINT NOT NULL,
    currency VARCHAR(8) NOT NULL,
    booked_at TIMESTAMP NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_txns_case ON transactions(case_id);
CREATE INDEX idx_txns_from ON transactions(from_account);
CREATE INDEX idx_txns_to ON transactions(to_account);

CREATE TABLE subjects (
    subject_id VARCHAR(64) PRIMARY KEY,
    case_id VARCHAR(64) REFERENCES cases(case_id),
    name_zh VARCHAR(256),
    name_en VARCHAR(256),
    account VARCHAR(128) NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_subjects_case ON subjects(case_id);
EOF

cat > infra/db/postgres-seed.sql << 'EOF'
-- 221b PostgreSQL Seed Data (for demo)

-- Insert demo case
INSERT INTO cases (case_id, tenant_id, case_key, status) VALUES
('case-demo-001', 'bank-hk-01', 'HK001', 'open');

-- Insert demo transactions
INSERT INTO transactions (txn_id, case_id, from_account, to_account, amount_minor, currency, booked_at) VALUES
('t1', 'case-demo-001', 'HK001', 'HK002', 5000000, 'HKD', '2026-03-15 10:00:00'),
('t2', 'case-demo-001', 'HK002', 'HK003', 3000000, 'HKD', '2026-03-15 14:00:00');

-- Insert demo subjects
INSERT INTO subjects (subject_id, case_id, name_zh, name_en, account) VALUES
('subj-1', 'case-demo-001', '张伟', 'ZHANG Wei', 'HK001');
EOF

cat > infra/db/neo4j-init.cypher << 'EOF'
// 221b Neo4j Initialization

CREATE CONSTRAINT account_id IF NOT EXISTS FOR (a:Account) REQUIRE a.id IS UNIQUE;
CREATE INDEX account_tenant IF NOT EXISTS FOR (a:Account) ON (a.tenant_id);

// Demo data
CREATE (a1:Account {id: 'HK001', tenant_id: 'bank-hk-01', name: 'ZHANG Wei'})
CREATE (a2:Account {id: 'HK002', tenant_id: 'bank-hk-01', name: 'LI Ming'})
CREATE (a3:Account {id: 'HK003', tenant_id: 'bank-hk-01', name: 'WANG Fang'})

CREATE (a1)-[:TRANSFERRED {txn_id: 't1', amount: 5000000, currency: 'HKD', booked_at: datetime('2026-03-15T10:00:00')}]->(a2)
CREATE (a2)-[:TRANSFERRED {txn_id: 't2', amount: 3000000, currency: 'HKD', booked_at: datetime('2026-03-15T14:00:00')}]->(a3);
EOF

echo "✅ Created database initialization scripts"
```

---

### 阶段 4: 创建 Python Agent

#### 4.1 创建 221b-ai-agent 基本结构

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-ai-agent

# 创建目录结构
mkdir -p tools
mkdir -p tests

# 创建 requirements.txt
cat > requirements.txt << 'EOF'
# Agent Framework
langgraph>=0.0.20
langchain>=0.1.0
anthropic>=0.18.0

# HTTP Client
httpx>=0.26.0
pydantic>=2.5.0

# MCP
mcp>=0.1.0

# Testing
pytest>=7.4.0
pytest-asyncio>=0.21.0

# Development
uvicorn>=0.25.0
fastapi>=0.109.0
EOF

# 创建 pyproject.toml
cat > pyproject.toml << 'EOF'
[project]
name = "221b-ai-agent"
version = "0.1.0"
description = "AI Agent for 221b AML Investigation Platform"
requires-python = ">=3.11"
dependencies = [
    "langgraph>=0.0.20",
    "langchain>=0.1.0",
    "anthropic>=0.18.0",
    "httpx>=0.26.0",
    "pydantic>=2.5.0",
    "uvicorn>=0.25.0",
    "fastapi>=0.109.0",
]

[project.optional-dependencies]
dev = [
    "pytest>=7.4.0",
    "pytest-asyncio>=0.21.0",
]

[build-system]
requires = ["setuptools>=68.0"]
build-backend = "setuptools.build_meta"
EOF

# 创建 .env.example
cat > .env.example << 'EOF'
ANTHROPIC_API_KEY=your-api-key-here
BACKEND_URL=http://localhost:8000
LOG_LEVEL=INFO
EOF

# 创建 README.md
cat > README.md << 'EOF'
# 221b-ai-agent

Python AI Agent for 221b AML Investigation Platform.

## Features

- LangGraph orchestration
- MCP Tools for backend API calls
- Claude API integration

## Setup

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
```

## Run

```bash
# Copy .env.example to .env and fill in your API key
cp .env.example .env

# Start agent server
uvicorn agent:app --host 0.0.0.0 --port 7000 --reload
```

## Test

```bash
pytest
```
EOF

# 创建基本的 agent.py
cat > agent.py << 'EOF'
"""
221b AI Agent
"""
from fastapi import FastAPI
from pydantic import BaseModel

app = FastAPI(title="221b-ai-agent")

class Query(BaseModel):
    text: str

@app.get("/health")
async def health():
    return {"status": "ok"}

@app.post("/query")
async def query(q: Query):
    # TODO: Implement LangGraph agent
    return {"result": f"Received: {q.text}"}
EOF

# 创建 Dockerfile
cat > Dockerfile << 'EOF'
FROM python:3.11-slim

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY . .

CMD ["uvicorn", "agent:app", "--host", "0.0.0.0", "--port", "7000"]
EOF

echo "✅ Created 221b-ai-agent structure"
```

---

### 阶段 5: 正确的推送方法

在 GitHub 上新建四个空 repository，都不要勾选 README、.gitignore、license。再新建一个 Project，名字也叫 `221b-explore`，把这四个 repository 链进去。Project 的地址和 repository `221b-explore` 的地址不是同一个。

| 本地目录 | GitHub repository | 推上去的内容 |
|---|---|---|
| 根目录里的公共文件 | `leixiaoxiao7/221b-explore` | README、Makefile、docker-compose、docs、infra、scripts、deploy。不含三个代码目录 |
| 从 `3264fa2` 恢复出的 Go 树 | `leixiaoxiao7/221b-go` | 只有 Go module，`go.mod` 在仓库根目录 |
| `221b-explore/221b-web` | `leixiaoxiao7/221b-web` | 只有 Vue 前端 |
| `221b-explore/221b-ai-agent` | `leixiaoxiao7/221b-ai-agent` | 只有 Python Agent |

根仓库的 `.gitignore` 必须包含：

```
/221b-go/
/221b-web/
/221b-ai-agent/
```

推送前在根目录执行 `git status`，这三个路径不能出现在待提交文件里。现有根目录 `.git` 里已经跟踪了它们，所以不能把当前 `main` 推到 `221b-explore`。实施时另起一份只含公共文件的提交。不要 `git push --force`。

#### 5.1 推送 221b-go

```bash
cd /tmp/221b-go-restore
git remote remove origin 2>/dev/null || true
git remote add origin git@github.com:leixiaoxiao7/221b-go.git
git push -u origin main
```

推送前确认根目录是 Go 代码，而不是平台目录：

```bash
test -f go.mod && test ! -d 221b-web && test ! -d 221b-ai-agent
```

#### 5.2 推送 221b-web

在子目录里新建仓库。不要在 `221b-explore` 根目录 `git add`。

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-web
git init -b main
git add index.html package.json package-lock.json vite.config.js README.md Dockerfile src
git commit -m "chore: publish the 221b-web investigation board"
git remote add origin git@github.com:leixiaoxiao7/221b-web.git
git push -u origin main
```

`node_modules/`、`dist/`、`.vite/` 不要加进去。

#### 5.3 推送 221b-ai-agent

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-ai-agent
git init -b main
git add agent.py pyproject.toml requirements.txt Dockerfile README.md .env.example tools tests
git commit -m "chore: publish the 221b-ai-agent skeleton"
git remote add origin git@github.com:leixiaoxiao7/221b-ai-agent.git
git push -u origin main
```

`.env` 和 `.venv/` 不要加进去。

#### 5.4 推送 221b-explore（只有公共文件）

不要 `git add .`。只加入公共文件，并确认三个代码目录被忽略。远程是新建的 `221b-explore`，不是 `221b-go`。

推完四个 repository 之后，在 GitHub 新建 Project `221b-explore`，把 `221b-explore`、`221b-go`、`221b-web`、`221b-ai-agent` 四个 repository 都链上。这只影响看板，不改变任何一个仓库里的文件。

---

### 阶段 6: 验证和测试

#### 6.1 验证目录结构

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore

echo "==> Checking directory structure..."

tree -L 2 -I 'node_modules|.venv|.git' || ls -la

echo ""
echo "Expected structure:"
echo "  ✓ 221b-go/"
echo "  ✓ 221b-web/"
echo "  ✓ 221b-ai-agent/"
echo "  ✓ infra/"
echo "  ✓ docker-compose.yaml"
echo "  ✓ Makefile"
echo "  ✓ README.md"
```

#### 6.2 测试 Makefile 命令

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore

# 测试 help
make help

# 测试 setup (不运行,只显示)
make -n setup

echo "✅ Makefile commands verified"
```

#### 6.3 测试 Docker Compose

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore

# 验证 docker-compose.yaml 语法
docker-compose config

# 启动数据库测试
docker-compose up -d postgres redis

# 等待启动
sleep 5

# 检查状态
docker-compose ps

# 停止
docker-compose down

echo "✅ Docker Compose verified"
```

---

## 实施检查清单

完成后检查以下项目:

### Git 仓库
- [ ] GitHub Project `221b-explore` 链了四个 repository，Project 里没有源码文件
- [ ] repository `221b-explore` 只有公共文件，`git ls-files` 里没有 `221b-go/`、`221b-web/`、`221b-ai-agent/`
- [ ] `221b-go` 的 `origin` 是 `git@github.com:leixiaoxiao7/221b-go.git`，`go.mod` 在该仓库根目录
- [ ] `221b-web` 的 `origin` 是 `git@github.com:leixiaoxiao7/221b-web.git`
- [ ] `221b-ai-agent` 的 `origin` 是 `git@github.com:leixiaoxiao7/221b-ai-agent.git`
- [ ] 四个仓库都能单独 clone；clone 代码仓库时不会带上另外两个代码目录

### 文件结构
- [ ] 根目录有 `docker-compose.yaml`
- [ ] 根目录有 `Makefile`
- [ ] 根目录有 `README.md`
- [ ] 根目录有 `.gitignore`
- [ ] `infra/db/` 有数据库初始化脚本
- [ ] `221b-ai-agent/` 有基本结构

### 子项目
- [ ] `221b-go/` 保持原有结构
- [ ] `221b-web/` 保持原有结构
- [ ] `221b-ai-agent/` 有 `requirements.txt`
- [ ] 各子项目的 README.md 已更新

### 功能测试
- [ ] `make help` 显示命令列表
- [ ] `docker-compose config` 无错误
- [ ] `make setup` 可以安装依赖 (实际运行时)
- [ ] `make demo` 可以启动全栈 (实际运行时)

---

## 后续开发工作流

### 日常开发

```bash
# 1. 只拉取正在改的那个仓库
cd 221b-go && git pull    # 或 cd 221b-web / 221b-ai-agent

# 2. 回到工作区，启动数据库
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore
make db-up

# 3. 启动你要开发的服务
make backend   # 或 make agent, make web

# 4. 修改代码...

# 5. 运行测试
make test-backend  # 或 test-agent, test-web

# 6. 在该子项目目录里提交并推送，不要在 221b-explore 根目录 git add
cd 221b-go
git add internal/server/http.go
git commit -m "feat(backend): add new API"
git push
```

### 添加新功能

```bash
# 1. 进入要改的那个仓库再开分支
cd 221b-go
git checkout -b feature/new-api

# 2. 开发...

# 3. 测试
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore
make test-backend

# 4. 提交并推这个仓库，不要推 221b-explore 根目录
cd 221b-go
git commit -m "feat: add new API"
git push -u origin feature/new-api
```

### 更新依赖

```bash
# Go
cd 221b-go && go get -u ./... && go mod tidy

# Python
cd 221b-ai-agent && .venv/bin/pip install --upgrade -r requirements.txt

# Node.js
cd 221b-web && npm update
```

---

## 故障排除

### 问题: 又把三个子项目推进了同一个远程

停在推送前。`221b-go` 的仓库根目录必须有 `go.mod`，并且不能出现 `221b-web/` 或 `221b-ai-agent/`。如果远程已经推错，在 GitHub 上删掉那个仓库，按阶段 1.1 和阶段 5.1 只推 Go 树。不要 `git push --force`。

### 问题: Docker Compose 端口冲突

```bash
# 检查端口占用
lsof -i :8000
lsof -i :5432

# 修改 docker-compose.yaml 端口映射
# 例如: "15432:5432" 代替 "5432:5432"
```

### 问题: 子项目依赖安装失败

```bash
# Go: 清理缓存
cd 221b-go && go clean -modcache

# Python: 重建虚拟环境
cd 221b-ai-agent && rm -rf .venv && python3 -m venv .venv

# Node.js: 清理 node_modules
cd 221b-web && rm -rf node_modules && npm install
```

---

## 面试演示脚本

### 1. 克隆仓库 (30 秒)

```bash
git clone git@github.com:leixiaoxiao7/221b-go.git
git clone git@github.com:leixiaoxiao7/221b-web.git
git clone git@github.com:leixiaoxiao7/221b-ai-agent.git
```

### 2. 安装依赖 (2 分钟)

```bash
make setup
```

### 3. 启动全栈 (1 分钟)

```bash
make demo
```

### 4. 演示功能 (5 分钟)

```bash
# 打开浏览器
open http://localhost:5173  # Web UI
open http://localhost:7474  # Neo4j Browser

# 调用 API
cd scripts && ./demo.sh
```

### 5. 讲解架构 (5 分钟)

展示:
- 一个 Project 下面四个 repository，代码仓库可以分开 pull
- 三层架构 (service/biz/data)
- MCP Tools 集成
- 图数据库资金链路

---

## 完成

执行以上所有步骤后,你将得到:

✅ GitHub Project `221b-explore` 只做聚合，不存文件  
✅ repository `221b-explore` 只存公共文件  
✅ `221b-go`、`221b-web`、`221b-ai-agent` 三个代码仓库可以分开 clone 和 pull  
✅ 目录名没有改  
✅ 没有把整棵工作区推进 `leixiaoxiao7/221b-go`  

---

**生成时间**: 2026-11-21  
**执行者**: Grok 4.7 或手动执行  
**预计耗时**: 15-30 分钟
