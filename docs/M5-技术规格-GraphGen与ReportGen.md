# M5 技术规格：GraphGen 与 ReportGen

**版本**: 1.0  
**日期**: 2026-12-11  
**状态**: 技术规格（无完整实现）  
**仓库**: `221b-ai-agent`（本文件放在父仓库 `docs/`，与 M3 规格同一位置）

实现时以本文件和当前代码为准。`docs/221b-langgraph-implementation-plan.md` 与 `docs/实施计划-性价比优化版.md` 里的 M5 草稿使用了 Go MCP 不存在的字段，不要照抄。

---

## 1. 范围

M4 已交付 QuickQuery：`POST /query/quick`，图为 `mcp_call → END`，无 LLM。M5 在同一进程上增加两条图：

| 图 | 路径 | LLM |
|---|---|---|
| GraphGenerationGraph | `POST /graph/generate` | 0 次 |
| ReportGenerationGraph | `POST /report/analysis` | 成功路径恰好 1 次 `LLMRouter.call_with_fallback` |

约束：

- `thread_id == case_id`。请求体不接收 `thread_id`。服务端写入 `thread_id = case_id`，checkpoint 使用 `get_checkpoint_config(case_id)`。
- 不修改 `221b-go`、`221b-web`。
- 不修改 `POST /query` 的回显，不修改 QuickQuery 的状态、节点和 `checkpoint_ns`（空字符串）。
- 不调用 `propose_finding`。报告只返回草稿。
- 不新增 LLM 客户端。ReportGen 只走已有 `services/llm/router.py` 的 `call_with_fallback`。
- GraphGen 不调用 LLM，也不调用 `trace_funds`。
- M7 只留 memory stub。M8 缓存不进入 M5。

已有模块直接复用，不重写：

| 模块 | M5 用法 |
|---|---|
| `services/mcp_client.py` | `get_case_brief` / `expand_neighborhood` / `trace_funds` |
| `utils/parallel.py` | `parallel_mcp_calls`，签名保持不变 |
| `services/llm/router.py` | `call_with_fallback(..., task_type="report")` |
| `core/checkpointer.py` | `get_checkpointer`、`get_checkpoint_config`；不改函数签名 |
| `api/quick_query.py` | HTTP 错误映射的参照 |

---

## 2. Go MCP JSON（对齐当前门）

工具结果是 MCP `content[0].text` 里的 JSON 对象，由 `MCPClient._parse_tool_result` 解析。下面是 Go 结构体的 JSON 名（`221b-go/internal/mcphandler/tools.go`）。

### 2.1 `expand_neighborhood`

入参：

| 字段 | 必须 | 说明 |
|---|---|---|
| `case_id` | 是 | |
| `node_id` | 否 | 图节点 id。省略时 Go 用案件成员列表的第一项 |
| `max_hops` | 否 | 整数 |

Go 边界（`internal/biz/observation/limits.go` 与 `GetGraph`）：

- 未传 `max_hops` 时，handler 使用 1。
- 传入 `0` 时，`GetGraph` 把它改成 `DefaultHops = 1`。M5 **不要发送 0**。
- `max_hops > 3`（`HardMaxHopsGraph`）返回工具错误。
- 子图节点上限 300，超出时 `truncated: true`。

出参：

```json
{
  "nodes": [
    {"id": "acct:6220001", "kind": "account", "label": "6220001"}
  ],
  "edges": [
    {
      "id": "txn:t1",
      "kind": "transacted",
      "from": "acct:6220001",
      "to": "acct:6220002",
      "txn_id": "t1",
      "amount_minor": 150000,
      "currency": "HKD",
      "booked_at": "2024-06-01T08:00:00Z"
    }
  ],
  "truncated": false
}
```

节点只有 `id`、`kind`、`label`。边的端点字段是 `from`、`to`。金额字段是 `amount_minor`（整数，最小货币单位）加可选 `currency`。`txn_id`、`amount_minor`、`currency`、`booked_at` 仅在 Go 侧有交易 id 时出现；键缺失表示没有该值，不是 0。

边上还会出现 `kind: "owns"`（无金额）和 `kind: "same_name_candidate"`。聚合只把 `kind == "transacted"` 算作资金边。

禁止读取这些不存在的字段：`source`、`target`、`amount`、`transaction_count`、`total_amount`、`is_offshore`、`days_active`、`velocity`、`name`。

### 2.2 `get_case_brief`

入参：`case_id`。

出参：

```json
{
  "case_id": "case-hk-001",
  "state": "running",
  "evidence": [
    {
      "id": "ev-case-hk-001-001",
      "kind": "kyc_profile",
      "status": "pending",
      "summary": {"type": "kyc_profile"}
    }
  ],
  "members": [
    {"id": "acct:6220001", "kind": "account", "label": "6220001"}
  ]
}
```

证据主键是 `evidence[].id`。引用校验只用这个字段。不要读 `evidence_id`（那是 `radix_search` 命中上的字段，本里程碑不调用该工具）。`summary` 原样交给报告提示，不从中推导风险分。

### 2.3 `trace_funds`

入参（与 `MCPClient.trace_funds` 一致）：

| 字段 | 必须 | 说明 |
|---|---|---|
| `case_id` | 是 | |
| `from_account` | 是 | 账户号，不是图节点 id |
| `since` | 是 | RFC3339 |
| `until` | 是 | RFC3339 |
| `to_account` | 否 | |
| `min_amount_minor` | 否 | |
| `max_hops` | 否 | 省略时 Go 用 4；硬上限 6 |
| `max_paths` | 否 | 省略时 Go 用 10；硬上限 20 |

Go handler 把 `Currency` 固定为 `HKD`，工具 schema 没有 `currency` 入参。M5 不发送 `currency`。因此这条轨迹只覆盖 HKD 的 `transacted` 边。邻域里其他币种仍然留在 GraphGen 里，报告不得把「trace 无路径」写成「没有其他币种交易」。

`from_account` 与节点 id 的关系（Go `AccountNodeID`）：成员判断用的 id 是 `"acct:" + from_account`。路径 `node_ids[0]` 也是这个 id。

规范化（仅此一条）：

- 若调用方传入的字符串以 `acct:` 开头，发给 MCP 的 `from_account` 是去掉这一个前缀后的余下部分。
- 其他 id（例如种子数据里的 `node-acct-...`）原样转发。对不上成员时 Go 返回工具错误，M5 映射为 HTTP 502，不猜测前缀。

时间与跳数（Go `Trace`）：下一跳的 `booked_at` 晚于上一跳，且落在 `[since, until]` 内；跳数有上限。这不是同一笔资金的同一性证明。提示词和报告约束使用这一句，原文进入提示，测试断言它出现：

> trace_funds 是带跳数上限的时间单调游走，不能写成同一笔资金的证明。

窗口：`until - since > 31 天` 时 Go 拒绝。M5 在进图之前用同一边界返回 400。等于 31 天允许。

出参只有：

```json
{
  "paths": [
    {
      "node_ids": ["acct:6220001", "acct:6220002"],
      "txn_ids": ["t1"]
    }
  ],
  "truncated": false
}
```

没有金额、没有 `edge_ids`。报告里的金额只能用邻域边的 `txn_id` 去对 `txn_ids`。对不上的交易 id 只引用 id，不补金额。

---

## 3. 状态

文件：`models/states.py`。保持 `total=False`。节点返回**变更字段**，不回写整份 state（与 `nodes/quick_query_nodes.py` 相同）。

`QuickQueryState`、`ChatbotState`、`SOPExecutionState` 不改。

Checkpoint 合并会保留未传入的旧键。每个 HTTP 请求的初始 state 必须显式写下表中的输出键（空列表、`None` 或新的 `metadata`），避免同案上一次运行残留。

### 3.1 新增 `GraphGenState`

| 字段 | 类型 | 角色 |
|---|---|---|
| `case_id` | `str` | 输入 |
| `thread_id` | `str` | 输入，等于 `case_id` |
| `sub` | `str` | 委托 token 的 `sub`，来自 API `user_id` |
| `tenant` | `str` | 委托 token 的 `tenant` |
| `run_id` | `str` | 每次 HTTP 请求新的 UUID |
| `node_ids` | `list[str]` | 可选种子；空则从 brief 成员解析 |
| `max_hops` | `int` | 1..3，默认 2 |
| `seeds` | `list[str]` | `resolve_seeds` 写出 |
| `neighborhoods` | `list` | 与 seeds 对齐；失败项为 `None` |
| `graph_raw` | `dict \| None` | 合并后的 `{nodes, edges, truncated}` |
| `aggregates` | `dict \| None` | `node_id →` 度数与分币种金额 |
| `render_spec` | `dict \| None` | 给前端的规格，见 §4 |
| `error` | `str \| None` | 失败原因；成功为 `None` |
| `metadata` | `dict` | 见 §3.3 |

### 3.2 扩展 `ReportGenerationState`

类名保持 `ReportGenerationState`。增加别名，图和测试从别名导入：

```python
ReportGenState = ReportGenerationState
```

保留已有占位字段，M5 图不写它们：`sections`、`final_report`。`report_type` 固定为 `"analysis"`。

在占位字段之外增加：

| 字段 | 类型 | 角色 |
|---|---|---|
| `sub` / `tenant` / `run_id` | `str` | 同 GraphGen |
| `output_language` | `str` | `zh-HK`（默认）/ `zh-CN` / `en` |
| `node_id` | `str \| None` | 单次 `expand_neighborhood` 的中心；空则省略该参数 |
| `max_hops` | `int` | 邻域跳数，1..3，默认 2 |
| `from_account` | `str \| None` | 有值才把 `trace_funds` 放进并行调用 |
| `since` / `until` | `str \| None` | RFC3339；与 `from_account` 三者同时存在才追踪 |
| `to_account` | `str \| None` | |
| `min_amount_minor` | `int \| None` | |
| `trace_max_hops` | `int \| None` | 1..6 |
| `trace_max_paths` | `int \| None` | 1..20 |
| `case_brief` | `dict \| None` | `get_case_brief` |
| `graph_data` | `dict \| None` | 单次 expand 原文 |
| `fund_trace` | `dict \| None` | 未请求追踪时保持 `None`，不算错误 |
| `mcp_errors` | `list[str]` | 并行调用里失败项的消息，顺序与调用一致 |
| `retrieved_memory` | `list` | M7 stub，恒为 `[]` |
| `report_markdown` | `str` | LLM 正文 |
| `evidence_citations` | `list[str]` | 出现过的括号 id，去重且保持出现顺序 |
| `invalid_citations` | `list[str]` | 不在 `evidence[].id` 中的 id |
| `llm_provider` / `llm_model` | `str \| None` | `LLMCompletionResult` |
| `error` | `str \| None` | |
| `metadata` | `dict` | |

### 3.3 `metadata` 键

无 reducer，节点要改 metadata 时先 `dict(state.get("metadata") or {})` 再写回。

| 键 | 值 |
|---|---|
| `cache` | 首个节点设为 `"skipped"`，后续节点保留 |
| `memory` | ReportGen 的 memory 节点设为 `"stub"` |
| `latency_ms` | 该节点耗时，毫秒，保留两位小数 |
| `partial` | GraphGen 部分种子失败时 `true` |
| `mcp_errors` | GraphGen 使用；ReportGen 用状态字段 `mcp_errors` |
| `node_conflicts` | 合并时同一节点 id 的 label/kind 不一致 |

---

## 4. GraphGen

### 4.1 节点流

```mermaid
flowchart LR
  startNode([START]) --> resolveSeeds[resolve_seeds]
  resolveSeeds -->|error| stopNode([END])
  resolveSeeds -->|seeds 为空| aggregate[aggregate]
  resolveSeeds -->|有种子| expand[expand]
  expand -->|全部失败| stopNode
  expand -->|至少一次成功| aggregate
  aggregate --> renderSpec[render_spec]
  renderSpec --> stopNode
```

| 节点 | 文件 | 行为 |
|---|---|---|
| `resolve_seeds` | `nodes/graph_gen_nodes.py` | 决定种子。不调用 expand |
| `expand` | 同上 | 只调用 `expand_neighborhood` |
| `aggregate` | 同上 | 无 I/O，调用 `services/graph_rules.py` |
| `render_spec` | 同上 | 无 I/O，写出 `render_spec` |

条件边函数：`route_after_seeds`、`route_after_expand`。返回下一个节点名或 `END`。

`resolve_seeds`：

1. `node_ids` 非空：`seeds = node_ids`（API 已限制长度 ≤ 8）。不调用 MCP。
2. `node_ids` 为空：调用 `get_case_brief`。
   - `accounts` = 成员里 `kind` 小写后包含 `"account"` 且有 `id` 的 id，保持原顺序，最多 8 个。与 QuickQuery `_pick_neighborhood_center` 的 kind 判断相同，但这里取全部账户而不只第一个。
   - 没有账户成员时，若 `members[0].id` 存在，种子为这一个 id。
   - 成员为空：`seeds = []`，`graph_raw = {nodes: [], edges: [], truncated: false}`，`error = None`，走向 aggregate。这是空图成功，不是错误。
3. brief 抛 `MCPError`：`error` 为 `"MCPError 子类名: 消息"`，走向 END，`render_spec` 保持 `None`。

`expand`：对每个 seed 构造一个调用，交给 `parallel_mcp_calls`（§5.2）。每个 kwargs：

```python
{
  "case_id": case_id,
  "node_id": seed,
  "max_hops": max_hops,
  "sub": sub,
  "tenant": tenant,
  "run_id": run_id,
}
```

全部参数用关键字，因为 `parallel_mcp_calls` 执行 `func(**kwargs)`。`expand_neighborhood` 的 `node_id` / `max_hops` 本身也是关键字参数。

结果与 seeds 等长。`BaseException` 记入 `metadata.mcp_errors`，该槽为 `None`。至少一条成功则继续。全部失败则 `error` 为这些消息用 `"; "` 连接，走向 END。

MCP 客户端工厂与 QuickQuery 分开：本模块自己的 `set_mcp_client_factory` / `reset_mcp_client_factory`。节点内 `try/finally` 里 `aclose()`。

### 4.2 纯规则（`services/graph_rules.py`）

只读 §2.1 的可见字段。函数签名（实现时按此命名，便于单测直接调用）：

```python
def merge_neighborhoods(payloads: list[dict]) -> dict: ...
def aggregate_edges(graph: dict) -> dict[str, dict]: ...
def classify_tier(in_degree: int, out_degree: int) -> str: ...
def score_account(in_degree: int, out_degree: int, tier: str) -> tuple[int, str, list[str]]: ...
def longest_transacted_path(graph: dict, *, max_edges: int = 3) -> dict | None: ...
def build_render_spec(graph: dict, aggregates: dict, *, now: str, case_id: str) -> dict: ...
```

`now` 由节点传入（UTC，`YYYY-MM-DDTHH:MM:SSZ`），纯函数内部不读时钟。

**合并**

- 节点以 `id` 为键，先出现者保留。后出现的 `kind` 或 `label` 不同则追加 `node_conflicts`，不改变保留值。
- 边以 `id` 为键，先出现者保留。
- 输出 `nodes`、`edges` 按 `id` 升序。
- `truncated` 为任一输入 `truncated is True`。调用失败不计入 `truncated`。

**边聚合**（仅 `kind == "transacted"`）

对每条此类边：`out_degree[from] += 1`，`in_degree[to] += 1`。`amount_minor` 缺失仍计入度数。

金额加入 `in_amount_minor_by_currency[to][currency]` 与 `out_amount_minor_by_currency[from][currency]`，当且仅当：

- `amount_minor` 是 `int` 且不是 `bool`
- `currency` 是非空 `str`

否则该边只贡献度数。不同币种不相加。

**层级**（只对 `kind == "account"`；分支顺序与 `221b-web/src/composables/useAIGraph.js` 的 `classifyTiers` 相同）

| 顺序 | 条件 | tier |
|---|---|---|
| 1 | 入度 = 0 且 出度 > 0 | `source` |
| 2 | 入度 ≥ 2 且 出度 ≤ 1 | `hub` |
| 3 | 入度 > 0 且 出度 = 0 | `exit` |
| 4 | 入度 > 0 且 出度 > 0 | `relay` |
| 5 | 其余 | `isolated` |

因此入度 ≥ 2 且出度 = 0 的账户是 `hub`，不是 `exit`。`exit` 只可能是入度 = 1、出度 = 0。

`kind == "subject"` 的 tier 固定 `owner`，不看 `owns` 边。其他 kind 的 tier 为 `other`。

**分数**（仅账户；整数，上限 100）

| 条件 | 分 |
|---|---|
| 入度 ≥ 3 | +25 |
| 出度 ≥ 3 | +25 |
| tier 为 `hub` | +30 |
| tier 为 `source` 且出度 ≥ 2 | +15 |
| tier 为 `relay` | +10 |

`exit` 与 `isolated` 没有额外加分。`exit` 的入度恒为 1，不会因为「出口」本身变成中风险或高风险。

`risk_level`：`score ≥ 55` 为 `high`，`≥ 25` 为 `medium`，否则 `low`。

`risk_reasons` 只包含命中的规则，模板固定（测试按全文匹配）：

| 规则 | 模板 |
|---|---|
| 入度 ≥ 3 | `入账笔数 {in_degree}（仅 kind=transacted）` |
| 出度 ≥ 3 | `出账笔数 {out_degree}（仅 kind=transacted）` |
| hub | `归集结构：入度 {in_degree}，出度 {out_degree}` |
| source 且出度 ≥ 2 | `源头结构：出度 {out_degree}，入度 0` |
| relay | `中转结构：入度 {in_degree}，出度 {out_degree}` |
| 账户且没有任何规则命中 | `无足够的 transacted 聚合信号` |

主体节点不进分数表。`risk_score = 0`，`risk_level = low`，`risk_reasons = ["主体节点，不参与 transacted 聚合"]`。

`ai_confidence`：分数 > 0 时为 `1`，否则为 `0`。这是给现有白板面板用的数字（高风险卡片会做 `ai_confidence * 100`）。它不是模型概率。`suggested_action` 按下表，只写工具名：

| tier | suggested_action |
|---|---|
| `source` / `relay` / `isolated` | `expand_neighborhood` |
| `hub` / `exit` | `trace_funds` |
| `owner` | `get_case_brief` |

**最长路径**

- 只走 `transacted`。
- 简单路径，节点不重复，最多 3 条边（与图跳数硬上限一致）。
- 取边数最多的一条。并列时取 `node_ids` 字典序最小的一条。起点按节点 id 升序尝试。
- 没有边则返回 `None`。
- `total_amount_minor`：该路径每条边都有整数 `amount_minor` 且 `currency` 全相同才求和，否则为 `null`。
- 展示串 `total_amount`：仅在有合计时，按白板 `formatMoney` 的规则写成 `"{currency} {major}"`，`major = amount_minor / 100`，两位小数。币种不一致或金额缺失时 `total_amount` 为 `""`。数值来源仍是 `total_amount_minor`，展示串只给面板的 `path.total_amount`。

`booked_at` 原样放在 `view.edges` 上。M5 不用它打分，也不生成「快速流转」「拆分」「回流」类模式。

**模式** `patterns[]`：谓词成立才输出。`confidence` 恒为 `1`（面板要乘 100）。`pattern_type` 只用下表三值。不要用 `layering`、`structuring`、`smurfing`、`round_tripping`、`rapid_movement`：当前白板会把这些代码显示成洗钱类型名称。

| pattern_type | 条件 | severity | description |
|---|---|---|---|
| `fan_in` | 存在账户入度 ≥ 2 | 入度 ≥ 3 则 `high`，否则 `medium` | `至少 1 个账户的 transacted 入度 ≥ 2` |
| `fan_out` | 存在账户出度 ≥ 2 且入度 ≤ 1 | 出度 ≥ 3 则 `high`，否则 `medium` | `至少 1 个账户的 transacted 出度 ≥ 2 且入度 ≤ 1` |
| `multi_hop` | 最长路径边数 ≥ 2 | `high` | `存在长度 ≥ 2 的 transacted 简单路径` |

**分组** `groups[]`：对 `source`、`relay`、`hub`、`exit`，该层账户数 ≥ 2 时一组。

| 字段 | 值 |
|---|---|
| `group_id` | `tier:{tier}` |
| `label` | 源头层 / 中转层 / 归集层 / 出口层 |
| `pattern` | tier 名本身 |
| `color` | `#b45309` / `#0f766e` / `#6d28d9` / `#dc2626`（与白板 `TIER_META` 相同） |
| `node_ids` | 该层账户 id，升序 |
| `description` | `kind=account 且 tier={tier} 的节点，共 {n} 个` |

不生成元节点，不生成 `origin: "ai"` 的边，不生成 PEP、离岸、实际控制人。

**下一步** `next_steps`：最多两条。

1. 若存在 `hub`：`id = "step-trace"`，`tool = "trace_funds"`，`target` 为入度最大的 hub，并列取最小 id。`text` 为 `对「{label}」调用 trace_funds 需要 from_account、since、until。from_account 是账户号；节点 id 以 acct: 开头时去掉前缀。`
2. 若存在 `source` 或 `relay`：`id = "step-expand"`，`tool = "expand_neighborhood"`，`target` 为这些账户中最小 id。`text` 为 `对「{label}」再调用 expand_neighborhood。`

### 4.3 `render_spec`

形状与白板 `generateAIKnowledgeGraph` 的返回值对齐，便于以后接到 `computeAITieredLayout` 和 `AIGraphAnalysisPanel`。M5 不改白板，白板仍走 mock。

```json
{
  "analysis_id": "graph-case-hk-001",
  "timestamp": "2026-12-11T00:00:00Z",
  "summary": "节点 2，边 1，其中 transacted 1。高风险 0，中风险 1。分数只来自入度、出度和层级规则。",
  "stats": {
    "node_count": 2,
    "entity_count": 2,
    "edge_count": 1,
    "transacted_edge_count": 1,
    "high_risk_count": 0,
    "medium_risk_count": 1,
    "pattern_count": 0,
    "truncated": false,
    "inferred_entity_count": 0,
    "inferred_edge_count": 0
  },
  "view": {
    "nodes": [
      {
        "id": "acct:6220001",
        "kind": "account",
        "label": "6220001",
        "tier": "source",
        "origin": "db",
        "risk_score": 15,
        "risk_level": "low",
        "risk_reasons": ["源头结构：出度 2，入度 0"],
        "ai_confidence": 1,
        "suggested_action": "expand_neighborhood"
      }
    ],
    "edges": [
      {
        "id": "txn:t1",
        "from": "acct:6220001",
        "to": "acct:6220002",
        "kind": "transacted",
        "origin": "db",
        "amount_minor": 150000,
        "currency": "HKD",
        "txn_id": "t1",
        "booked_at": "2024-06-01T08:00:00Z"
      }
    ]
  },
  "risk_nodes": [
    {
      "node_id": "acct:6220001",
      "node_label": "6220001",
      "tier": "source",
      "risk_score": 15,
      "risk_level": "low",
      "risk_reasons": ["源头结构：出度 2，入度 0"],
      "ai_confidence": 1,
      "suggested_action": "expand_neighborhood"
    }
  ],
  "groups": [],
  "key_paths": [
    {
      "path_id": "path-1",
      "label": "最长 transacted 路径",
      "node_ids": ["acct:6220001", "acct:6220002"],
      "edge_ids": ["txn:t1"],
      "hops": 1,
      "total_amount_minor": 150000,
      "currency": "HKD",
      "total_amount": "HKD 1,500.00",
      "risk_reason": "简单路径，边数 1，币种 HKD"
    }
  ],
  "patterns": [],
  "next_steps": []
}
```

`analysis_id` 为 `graph-{case_id}`。`entity_count` 等于 `node_count`。两个 `inferred_*` 恒为 0。

`summary` 模板：

`节点 {node_count}，边 {edge_count}，其中 transacted {transacted_edge_count}。高风险 {high_risk_count}，中风险 {medium_risk_count}。分数只来自入度、出度和层级规则。`

`truncated == true` 时在末尾加 `子图已截断。`

`risk_nodes` 含账户和主体，按 `risk_score` 降序、`node_id` 升序。`other` 只出现在 `view.nodes`（`risk_score: null`，无 `risk_level`）。

`key_paths` 无路径时为 `[]`。有路径时 `risk_reason` 为 `简单路径，边数 {hops}，币种 {currency}`；无法合计时为 `简单路径，边数 {hops}，币种不一致或金额缺失，未加总`。`label` 固定 `最长 transacted 路径`。

缺金额的边仍输出，`amount_minor` 与 `currency` 为 `null`，`txn_id` / `booked_at` 缺失则为 `null`。不要省略键。

空图：上述结构的空数组、计数 0、`summary` 使用同一模板，`error` 为 `null`，HTTP 200。

---

## 5. ReportGen

### 5.1 节点流

```mermaid
flowchart LR
  startNode([START]) --> mcpParallel[mcp_parallel]
  mcpParallel --> memoryRecall[memory_recall]
  memoryRecall -->|case_brief 失败| stopNode([END])
  memoryRecall -->|brief 存在| reasoning[reasoning]
  reasoning --> safetyCheck[safety_check]
  safetyCheck --> stopNode
```

| 节点 | 职责 |
|---|---|
| `mcp_parallel` | 并行 MCP。brief 失败则写 `error` 并不再调用 LLM |
| `memory_recall` | M7 stub，见 §8 |
| `reasoning` | 唯一的 LLM 调用 |
| `safety_check` | 用 `evidence[].id` 核对引用，不改 markdown |

`route_after_memory`：`state["error"]` 非空则 `END`，否则 `reasoning`。brief 失败时 memory 节点仍然执行，因此 `retrieved_memory` 仍是 `[]`。

### 5.2 `parallel_mcp_calls`

签名以 `utils/parallel.py` 为准，M5 不改这个函数：

```python
async def parallel_mcp_calls(
    calls: list[tuple[Callable[..., Any], dict[str, Any]]],
    *,
    return_exceptions: bool = True,
) -> list[Any]:
```

调用形态：`results = await parallel_mcp_calls(calls)`。使用默认 `return_exceptions=True`。空列表返回 `[]`。结果顺序与 `calls` 相同。元素可以是返回值或 `BaseException`。

`mcp_parallel` 的 `calls`：

1. 始终：`(client.get_case_brief, {"case_id": case_id, **ctx})`
2. 始终：`(client.expand_neighborhood, expand_kwargs)`  
   `expand_kwargs` 含 `case_id`、`max_hops`、`ctx`。仅当 `node_id` 非空时加入 `node_id`。
3. 仅当 `from_account`、`since`、`until` 三者都非空：`(client.trace_funds, trace_kwargs)`  
   `trace_kwargs` 含 `case_id`、规范化后的 `from_account`、`since`、`until`、`ctx`，以及请求里出现的 `to_account`、`min_amount_minor`、`max_hops`（状态字段 `trace_max_hops`）、`max_paths`（`trace_max_paths`）。未出现的可选键不要放进 kwargs。

`ctx` 为 `sub`、`tenant`、`run_id`。三次调用共用同一个 `run_id`。不在 M5 预签发 token；`MCPClient` 按现有逻辑为每次调用签发委托 token。

映射：

| 下标 | 成功 | 异常 |
|---|---|---|
| 0 | `case_brief` | `None`，并 `error = "get_case_brief failed: {exc}"` |
| 1 | `graph_data` | `None`，消息进 `mcp_errors`，不设置 `error` |
| 2（若有） | `fund_trace` | `None`，消息进 `mcp_errors`，不设置 `error` |

未请求 trace 时不追加第三项，`fund_trace` 保持 `None`，`mcp_errors` 不因此增加条目。

expand 或 trace 失败时仍进入 LLM。brief 失败时不进入 LLM。

### 5.3 提示与 LLM

新文件 `utils/prompts.py`，函数：

```python
def build_report_messages(state: ReportGenState) -> list[dict[str, str]]: ...
def project_report_context(state: ReportGenState) -> dict: ...
```

`reasoning` 调用：

```python
result = await router.call_with_fallback(
    build_report_messages(state),
    task_type="report",
    complexity=TaskComplexity.COMPLEX,
    temperature=0.3,
    max_tokens=4096,
)
```

消息两条：`role=system` 与 `role=user`。`AnthropicLLMProvider` 会把 `system` 从 messages 里拆出；`DeepSeekLLMProvider` 原样发送。不要新建 `core/llm_provider.py`。

`call_with_fallback` 的现有路由（M5 不改 `router.py`）：

- `task_type="report"` 没有单独分支。
- `complexity=COMPLEX` 且 `llm_provider=deepseek` 且配置了 `ANTHROPIC_API_KEY` 时，主提供方为 `anthropic`，链上下一个是 `deepseek`。
- 没有 Anthropic key 时主提供方保持 `deepseek`。
- `llm_routing_enabled` 为假时，主提供方就是 `settings.llm_provider`，与 task_type 无关。
- 链上全部失败时抛出 `RuntimeError("All LLM providers failed")`。API 映射为 503。

一次成功的 reasoning 只调用一次 `call_with_fallback`。提供方内部的 fallback 仍算这一次。

`project_report_context` 放进 user 消息的 JSON：

- `case_brief`：证据不超过 50 条时整份放入。超过 50 条时每条只留 `id`、`kind`、`status`。
- `graph_data`：边数 ≤ 100 时整份放入。超过 100 时只留 `truncated`、节点 `id/kind/label`、以及 `stats` 用的计数，不逐条放边。
- `fund_trace`：原样；未调用则为 `null`。
- `retrieved_memory`：`[]`。

提示必须包含的固定内容（单测断言子串，不断言整篇提示）：

- 五个标题：`案件概述`、`关键发现`、`资金流向`、`风险评估`、`建议`
- 引用格式：方括号内只能是 `evidence[].id` 的原文，例如 `[ev-case-hk-001-001]`
- 不得编造证据 id、金额、PEP、离岸实体
- §2.3 那句时间单调的原文
- `output_language` 的取值
- 金额保持 `amount_minor` 与 `currency`，不在正文里改单位含义
- `fund_trace` 为 `null` 时，`资金流向` 一节写明未调用 `trace_funds`
- trace 结果是 HKD 过滤后的路径；无路径不等于没有其他币种

`safety_check`：

- 用正则 `\[([^\[\]\s]+)\]` 从 `report_markdown` 抽取 id。
- 合法集合是 `case_brief["evidence"]` 里每个对象的 `id`。缺 `evidence`、非列表、元素无 `id` 时该集合为空。
- `evidence_citations`：按出现顺序去重。
- `invalid_citations`：不在合法集合中的 id，同样按出现顺序去重。
- 不修改 markdown，不因为存在非法引用而把 HTTP 改成 4xx。非法 id 出现在 200 响应的 `invalid_citations` 里。
- 证据为空且正文无引用：两个列表都是 `[]`，仍然 200。

报告测试通过注入 router 工厂完成，默认工厂为 `lambda: LLMRouter(get_settings())`。单测不访问网络。

---

## 6. HTTP API

两个路由各自文件：`api/graph.py`、`api/report.py`。在 `agent.py` 注册。lifespan 关闭顺序：先 dispose 两个新图的编译缓存，再 dispose QuickQuery 图，然后 `dispose_checkpointer()`、`dispose_engine()`。

编译方式对齐 `graphs/quick_query_graph.py`：懒加载单例、`compile_*_for_tests(checkpointer)`、`dispose_compiled_*`。

配置：

```python
config = get_checkpoint_config(case_id)
config["configurable"]["checkpoint_ns"] = "graph_gen"  # 报告图用 "report_gen"
```

`checkpoint_ns` 是 LangGraph `CheckpointNS` 的 configurable 字段。QuickQuery 继续只用 `get_checkpoint_config`，命名空间保持 `""`。不要改 `get_checkpoint_config`。

身份与 QuickQuery 相同：`user_id` 默认 `analyst_david`，`tenant` 默认 `bank-hk-01`。委托的 `roles` / `act` 仍用 `MCPClient` 默认值（`analyst`、`agent-sim`）。

Pydantic 缺字段或空 `case_id` 为 422。下表为进图之前的 400，`detail` 使用该英文原文。

| 条件 | detail |
|---|---|
| `max_hops` 不在 1..3 | `max_hops must be between 1 and 3` |
| `node_ids` 长度 > 8 | `node_ids exceeds 8` |
| `output_language` 不是三种之一 | `output_language must be zh-HK, zh-CN, or en` |
| 传了 `trace` 但缺 `from_account` 或 `since` 或 `until` | `trace requires from_account, since, and until` |
| `since` / `until` 不是 RFC3339 | `since and until must be RFC3339` |
| `until <= since` | `until must be after since` |
| 窗口长于 31 天 | `trace window exceeds 31 days` |
| `trace.max_hops` 不在 1..6 | `trace.max_hops must be between 1 and 6` |
| `trace.max_paths` 不在 1..20 | `trace.max_paths must be between 1 and 20` |
| `min_amount_minor < 0` | `min_amount_minor must be >= 0` |

进图之后的映射对齐 QuickQuery：

| 情况 | HTTP |
|---|---|
| `MCPTransportError` | 504 |
| `MCPAuthError`、`MCPHTTPError`、其他 `MCPError` | 502 |
| state `error` 非空（含 brief 失败、expand 全部失败） | 502，`detail` 为该 `error` |
| LLM 全部提供方失败 | 503 |
| 其他未捕获异常 | 503 |

200 的 `error` 字段为 `null`。失败不返回 200 加 `error` 正文。

### 6.1 `POST /graph/generate`

请求：

```json
{
  "case_id": "case-hk-001",
  "user_id": "analyst_david",
  "tenant": "bank-hk-01",
  "node_ids": ["acct:6220001"],
  "max_hops": 2
}
```

`node_ids` 默认 `[]`，`max_hops` 默认 `2`。

响应：

```json
{
  "case_id": "case-hk-001",
  "thread_id": "case-hk-001",
  "render_spec": {},
  "error": null,
  "elapsed_ms": 120
}
```

`render_spec` 为 §4.3。`elapsed_ms` 为整数毫秒。

### 6.2 `POST /report/analysis`

请求：

```json
{
  "case_id": "case-hk-001",
  "user_id": "analyst_david",
  "tenant": "bank-hk-01",
  "output_language": "zh-HK",
  "node_id": "acct:6220001",
  "max_hops": 2,
  "trace": {
    "from_account": "6220001",
    "since": "2024-06-01T00:00:00Z",
    "until": "2024-06-15T00:00:00Z",
    "to_account": null,
    "min_amount_minor": null,
    "max_hops": 4,
    "max_paths": 10
  }
}
```

`trace` 可省略。省略时不调用 `trace_funds`。`node_id` 可省略。`output_language` 默认 `zh-HK`，`max_hops` 默认 `2`。

响应：

```json
{
  "case_id": "case-hk-001",
  "thread_id": "case-hk-001",
  "report_type": "analysis",
  "report_markdown": "## 案件概述\n...",
  "evidence_citations": ["ev-case-hk-001-001"],
  "invalid_citations": [],
  "retrieved_memory": [],
  "llm": {"provider": "anthropic", "model": "claude-3-5-sonnet-20241022"},
  "mcp_errors": [],
  "error": null,
  "elapsed_ms": 800
}
```

`retrieved_memory` 在 M5 恒为 `[]`。`llm.model` 来自 `LLMCompletionResult.model`，不在规格里写死模型名。部分 MCP 失败且报告仍生成时，HTTP 200，`mcp_errors` 非空。

---

## 7. 测试与验收

命令与现有门禁一致：

```bash
cd 221b-ai-agent && .venv/bin/pytest -q -m unit
cd 221b-ai-agent && .venv/bin/pytest -q
```

`pytest -m unit` 不连 Docker、不连 Go、不读真实 API key。集成 / e2e 在 `:8100` 或 Agent PG `:5433` 不可达时 `pytest.skip`，与 QuickQuery 相同。默认 `pytest` 在端口关闭时仍应通过。

不把 P95 时延写成会失败的断言，也不要 `sleep` 伪造时延。1–2s / 3–5s 只作为手工演示目标：Go 门与 LLM 都可用时，GraphGen 目标 1–2s，ReportGen 目标 3–5s。

### 7.1 单元测试

| 文件 | 用例 |
|---|---|
| `tests/unit/test_graph_rules.py` | 层级五分支，含「入度 2、出度 0 → hub」；度数含无金额的 transacted；`owns` 不计入度数；分币种求和，币种不同不加总；`bool` 不算金额；分数与模板全文；`exit` 不加分；最长路径的并列取字典序；超过 3 条边被截断；无元节点；`pattern_type` 只有 `fan_in` / `fan_out` / `multi_hop`；`inferred_*` 为 0 |
| `tests/unit/test_graph_gen_nodes.py` | mock MCP。多种子 kwargs 含 `node_id` 与 `max_hops`，走 `parallel_mcp_calls`；一个种子失败仍合并另一个；全部失败写 `error` 且不产生 `render_spec`；无 `node_ids` 时先 brief，账户 kind 含 `account`；无成员得到空 `render_spec` 且 `error is None`；工厂与 QuickQuery 互不覆盖 |
| `tests/unit/test_report_gen_nodes.py` | 无 trace 时 calls 长度为 2，且没有 `trace_funds`；有 trace 时第三个 kwargs 含 `from_account`、`since`、`until`，`acct:` 前缀被去掉；expand 异常、brief 成功时仍调用 LLM 一次，且 `task_type=="report"`、`complexity==COMPLEX`、`temperature==0.3`；brief 异常时 LLM 调用次数为 0，`retrieved_memory==[]`；`metadata["cache"]=="skipped"`，`metadata["memory"]=="stub"` |
| `tests/unit/test_report_citations.py` | 合法 id 来自 `evidence[].id`；同形的 `evidence_id` 字段不进入合法集合；非法 id 留在 `invalid_citations`，markdown 不变；提示包含五个标题和 §2.3 的固定句 |
| `tests/unit/test_graph_report_api.py` | TestClient + mock 图或 mock 节点工厂。`thread_id` 响应等于 `case_id`；上表 400 的 `detail` 原文；`POST /query` 仍为 `{"result":"Received: ..."}` |

图编译测试使用 `MemorySaver` 与 `compile_*_for_tests`，放在 unit，不标 `integration`。断言两次不同图的 config：`thread_id` 相同且 `checkpoint_ns` 分别为 `graph_gen`、`report_gen`。

### 7.2 集成与 e2e

| 文件 | 条件 | 断言 |
|---|---|---|
| `tests/integration/test_graph_gen_graph.py` | `:8100` | `POST` 不经过这里；直接 `ainvoke` 编译图。`render_spec.view.edges[*]` 的端点键是 `from`/`to`。缺 `:8100` 则 skip |
| `tests/e2e/test_graph_report_api.py` | `:8100` 与 Agent PG `:5433` | `POST /graph/generate` 200 且 `thread_id==case_id`。报告 e2e 不调用真实 LLM：用工厂替换 router。未注入工厂且未设置对应 API key 时 skip 报告用例，图用例仍可跑 |

### 7.3 验收

- GraphGen 成功路径 LLM 调用次数为 0；ReportGen 成功路径 `call_with_fallback` 次数为 1。
- 规则输出只用 §2 的字段；单测里不出现 `source`/`target`/`amount`/`is_offshore` 作为读取键。
- `evidence` 引用只认 `id`。
- `trace_funds` 仅在三个必填入参齐全时出现，且 kwargs 使用 `from_account`、`since`、`until`。
- `retrieved_memory == []`，无 mem0、无向量查询。
- 两条新路径的 `metadata.cache == "skipped"`，无 Redis 缓存读写。
- `POST /query` 与 `POST /query/quick` 行为不变。
- `221b-go` 与 `221b-web` 无 diff。

---

## 8. M7 memory stub

`memory_recall_node` 只返回：

- `retrieved_memory: []`
- `metadata.memory: "stub"`（在副本上写入，保留 `cache`）

不读 `mem0_memory`，不计算 embedding，不访问 Redis。M7 替换该节点函数体时，状态字段名仍是 `retrieved_memory: list`。提示里的历史案例段对应空列表。

---

## 9. M8 不在本里程碑

M5 不新增 `services/cache_service.py`，不读写 Redis 缓存，不用 LangGraph cache。与 QuickQuery 相同，`metadata.cache` 写 `"skipped"`。缓存键、TTL、失效留在 M8。

---

## 10. 实现文件

| 路径 | 动作 |
|---|---|
| `models/states.py` | 新增 `GraphGenState`；扩展 `ReportGenerationState`；别名 `ReportGenState` |
| `services/graph_rules.py` | 新增，纯函数 |
| `nodes/graph_gen_nodes.py` | 新增 |
| `nodes/report_gen_nodes.py` | 新增 |
| `graphs/graph_generation_graph.py` | 新增 |
| `graphs/report_generation_graph.py` | 新增 |
| `utils/prompts.py` | 新增 |
| `api/graph.py` | 新增 |
| `api/report.py` | 新增 |
| `agent.py` | 注册路由；lifespan 释放编译图 |
| `utils/parallel.py` | 不改 |
| `services/llm/router.py` | 不改 |
| `services/mcp_client.py` | 不改 |

不新增：`core/llm_provider.py`、`services/llm/deepseek_caller.py`、`services/memory_service.py`、`services/cache_service.py`。

---

## 11. 与旧 M5 草稿的差异

| 旧草稿 | 本规格 |
|---|---|
| 边端点 `source` / `target`，金额 `amount` | `from` / `to` / `amount_minor` |
| 节点上的 `transaction_count`、`is_offshore`、`total_amount` | 不存在；度数和金额由边聚合 |
| `evidence_id` | brief 上是 `evidence[].id` |
| `trace_funds` 的 `source_account` 或空字符串 | 必填 `from_account`、`since`、`until` |
| GraphGen 在规则失败时调用 DeepSeek | GraphGen 无 LLM |
| 新的 `LLMProvider.generate` | `LLMRouter.call_with_fallback(task_type="report")` |
| `parallel_mcp_calls` 传位置参数或 `account_ids` | 现有签名：`(callable, kwargs_dict)`，`func(**kwargs)` |
| 推断元节点、PEP、离岸边 | 不生成 |
| M7 记忆召回、M8 缓存 | stub 与 `cache=skipped` |
