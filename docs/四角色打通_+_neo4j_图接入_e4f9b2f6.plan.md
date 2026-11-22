---
name: 四角色打通 + Neo4j 图接入
overview: ""
todos:
  - id: seed-rls-neo4j
    content: "seed-rich-data.sh: supervisor RLS 迁移 + 边金额 minor 单位 + Neo4j 同步段；schema.sql 对齐"
    status: completed
  - id: guide-docs
    content: 更新 富数据注入使用指南.md（账号↔personas、Neo4j 段、验证查询）
    status: completed
  - id: go-roles
    content: Go：dev login 白名单 + authz supervisor + rls.go cross_tenant + List 空租户 + investigation.go 角色门槛 + 测试
    status: completed
  - id: go-neo4j
    content: Go：neo4j-go-driver + internal/data/neo4j + wire_gen 接线 + GetGraph 分支回落 PG
    status: completed
  - id: web-personas
    content: Web：personas.js 五身份 + Login.vue 分组标注 + actions.js 权限 + CaseDetail tab 门控
    status: completed
  - id: web-graph
    content: Web：TabGraph.vue 改 SVG 图可视化（无新依赖）
    status: completed
  - id: e2e-verify
    content: 端到端：重跑 seed、各角色 curl 自检、go test 门禁、npm run build
    status: completed
  - id: docs-rules
    content: docs/interview-demo.md 更新 + .cursor/rules 与 .claude/context 失真条目修订
    status: completed
isProject: false
---

# 四角色打通 + Neo4j 图接入白板展示

## 现状结论（调研已证实）

- 实际数据链路已经是：白板 → Go `:8000` → PostgreSQL `221b`（b221-postgres:5432，RLS 走 `b221_app`）。工作区规则里"Go 用内存"已过时，以代码为准。
- 空案件根因有四个：
  1. [personas.js](221b-web/src/personas.js) 的 alice/bob/ingest/carol 与租户 `bank-other` 在注入数据里都不存在（注入用户是 analyst_david 等 12 人，租户只有 bank-hk-01/th-01/sg-01）。
  2. [login.go](221b-go/internal/server/dev/login.go) 的 `allowedDevRoles` 只认 `analyst/mlro/ingestor`，`external_client`/`supervisor` 直接 400。
  3. [investigation.go](221b-go/internal/service/investigation.go) 读接口只放行 `analyst|mlro`：Ingest 得 403，external_client/supervisor 没有任何读路径。
  4. [authz.go](221b-go/internal/pkg/authz/authz.go) `CanReadCase` 强制租户相等 + [schema.sql](deploy/db/schema.sql) RLS 无跨租户条款，supervisor 结构性看不到全部案件。
- Neo4j（b221-neo4j）在跑但没有任何代码读它；富图数据只在 PG `graph_nodes/graph_edges`；[TabGraph.vue](221b-web/src/TabGraph.vue) 只是两张表格。

## 目标数据流

```mermaid
flowchart LR
    Login["Login.vue 5 个身份"] --> Go["Go :8000"]
    Go -->|"GetGraph 优先"| Neo["Neo4j :7687<br/>Subject/Account + OWNS/TRANSACTED"]
    Go -->|"回落/案件与列表"| PG["PostgreSQL 221b<br/>cases + graph 表 (RLS)"]
    Neo --> Fallback["Neo4j 不可用时回落 PG BFS"]
    Go --> GraphTab["TabGraph.vue SVG 图"]
    Seed["seed-rich-data.sh"] --> PG
    Seed -->|"生成 Cypher 同步"| Neo
```

## Phase 1 — 注入数据覆盖 4 角色（221b-explore）

- 改 [scripts/seed-rich-data.sh](scripts/seed-rich-data.sh)：
  - 增加幂等 RLS 迁移：对 cases/alerts/orders/evidences/graph_nodes/graph_edges 的 `tenant_isolation` 和 audit_events 的 `audit_tenant_read`，重建为 `USING (tenant_id = current_setting('app.tenant_id', TRUE) OR current_setting('app.cross_tenant', TRUE) = '1')`（supervisor 跨租户只读）。
  - 修 `graph_edges.props.amount` 单位：改为 ×100 的 minor units（现在是大单位，Go [jsonattrs.go](221b-go/internal/data/repo/jsonattrs.go) 把 `amount` 直接当 `AmountMinor`）。
  - 末尾新增 Neo4j 同步段：清库 → 建约束/索引（复用 [neo4j-init.cypher](deploy/db/neo4j-init.cypher) 的模式）→ 用 `psql -At` 导出 graph_nodes/graph_edges 拼成 Cypher MERGE，经 `docker exec -i b221-neo4j cypher-shell` 写入。kind 映射：subject→`:Subject`、account→`:Account`；边 owns→`:OWNS`、transacted→`:TRANSACTED`（amount/currency/booked_at）。
  - 输出各角色可见案件数汇总，作为注入自检。
- 同步改 [deploy/db/schema.sql](deploy/db/schema.sql) 的策略定义（新卷一致）。
- 更新 [富数据注入使用指南.md](富数据注入使用指南.md)：测试账号与新 personas 对应表、Neo4j 同步说明、supervisor RLS 条款、cypher 验证查询。

## Phase 2 — Go 打通 4 角色（221b-go）

- [login.go](221b-go/internal/server/dev/login.go)：`allowedDevRoles` 增加 `external_client`、`supervisor`。
- [authz.go](221b-go/internal/pkg/authz/authz.go)：`CanReadCase` 对 `supervisor` 角色跳过租户相等检查（只读）。
- [rls.go](221b-go/internal/data/postgres/rls.go)：`setRLSContext` 在 principal 含 `supervisor` 时额外 `set_config('app.cross_tenant','1')`。
- [case_repo.go](221b-go/internal/data/repo/case_repo.go) `List`：`WHERE ($1 = '' OR tenant_id = $1)`，空租户=全租户（仍受 RLS 限制）。
- [investigation.go](221b-go/internal/service/investigation.go) 角色门槛：
  - `ListCases/GetCase/GetGraph/WatchCase`：放行 `analyst|mlro|external_client|supervisor`；ListCases 对 supervisor 传空租户；WatchCase 的 `readableCase` 用案件自身租户查事件流。
  - `Search`：放行 `analyst|mlro|supervisor`（对应 DB 权限矩阵）。
  - 写路径不动：ingest=ingestor、StartInvestigation/SubmitReview/TraceFunds/AdoptHit=analyst|mlro、ApproveReview=mlro、VerifyAudit=analyst|mlro。
- 测试：authz supervisor 用例 + service 角色门槛用例；门禁 `cd 221b-go && go test -race -count=1 ./...`。

## Phase 3 — Neo4j 接入 GetGraph（221b-go，你已选 Go 直连）

- `go.mod` 增加 `github.com/neo4j/neo4j-go-driver/v5`。
- 新建 `internal/data/neo4j/`：
  - `ConfigFromEnv`：`B221_NEO4J_URI`（默认 `neo4j://localhost:7687`）、`B221_NEO4J_USERNAME`、`B221_NEO4J_PASSWORD`、`B221_NEO4J_ENABLED`；启动时 ping，失败记日志并禁用（回落 PG）。
  - `CaseGraph(ctx, tenant, caseID)`：一条 Cypher 取该案件全部节点+关系，映射回 `model.Node/Edge`（label→kind、rel type→kind、amount→AmountMinor），沿用 `HardMaxNodes=300` 截断语义。
- [wire_gen.go](221b-go/cmd/b221/wire_gen.go)：初始化 Neo4j source 注入 service。
- `GetGraph`：source 可用时走 caseRepo 取案件 → `CanReadCase` → Neo4j 子图；出错或未启用回落现有 `obs.GetGraph`（PG BFS）。TraceFunds 继续走 PG。

## Phase 4 — 前端（221b-web，无新依赖）

- [personas.js](221b-web/src/personas.js)：5 个身份对齐注入用户——`analyst_david`(analyst, bank-hk-01)、`mlro_frank`(mlro, bank-hk-01)、`hk_client_alice`(external_client, bank-hk-01)、`supervisor_linda`(supervisor, 跨租户)、`analyst_grace`(analyst, bank-th-01，替代 Carol 做租户隔离演示)；`ingest`(ingestor) 单独 `group: 'api'`。
- [Login.vue](221b-web/src/Login.vue)：身份按钮显示"名称+角色+租户/权限说明"；Ingest 放"API 接入身份"一栏并标注"不用于浏览案件，灌告警后切换 analyst_david 查看"；JWT 占位示例改为 `analyst_david`。
- [actions.js](221b-web/src/actions.js)：浏览=4 角色+跨租户分析师；trace/adopt=analyst|mlro；search=analyst|mlro|supervisor；verifyAudit 从 `hasCase` 收紧为 analyst|mlro（对齐 Go）；ingestDemo=ingestor。
- [CaseDetail.vue](221b-web/src/CaseDetail.vue)：external_client 隐藏"资金"tab（无权限表单）。
- [TabGraph.vue](221b-web/src/TabGraph.vue)：改为 SVG 可视化——手写确定性布局（subject 居中、account 环形分布），节点按 kind 着色+标签，边带箭头和金额标注；原表格折叠保留作明细。验证 `cd 221b-web && npm run build`。

## Phase 5 — 端到端验证 + 文档

- 重跑 `./scripts/seed-rich-data.sh`（PG + RLS 迁移 + Neo4j 同步），cypher-shell 核对节点/边数与 PG 一致。
- 起 Go（`B221_DEV_LOGIN=1`、`B221_NEO4J_ENABLED=1`）后 curl 自检：david 15 案、grace 10 案、alice 15 案且 trace 403、linda 30 案跨租户、GetGraph 有节点边。
- 更新 [docs/interview-demo.md](docs/interview-demo.md) 演示步骤；同步修订 [.cursor/rules](.cursor/rules) 与 `.claude/context` 里已失真的条目（"Go 仍用内存"、"四 personas"、"Neo4j 不连接"）。

## 边界

- 不动 Agent DB（5433）、不动 proto、不提交 git（未点名）。RLS 策略变更只影响本地 demo 库。若 Neo4j 容器没起，整个 demo 自动回落 PG，不阻塞。