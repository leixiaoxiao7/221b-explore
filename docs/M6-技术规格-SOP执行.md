# M6 技术规格：SOP 执行

**版本**: 1.0  
**日期**: 2026-12-11  
**状态**: 技术规格（无完整实现）  
**仓库**: `221b-ai-agent`（本文件放在父仓库 `docs/`，与 M3、M5 规格同一位置）

实现时以本文件和当前代码为准。`docs/221b-langgraph-implementation-plan.md` 里的 M6 草稿使用了 Go MCP 不存在的入参，并调用了 `propose_finding`。不要照抄那段示例。

---

## 1. 范围

M4 已交付 QuickQuery（`POST /query/quick`，无 LLM）。M5 已交付 GraphGenerationGraph 与 ReportGenerationGraph。M6 在同一进程增加一条图：

| 图 | 路径 | LLM |
|---|---|---|
| SOPExecutionGraph | `POST /sop/execute` | 0 次 |

运行时约束：

- 成功、部分成功、失败三条路径都不调用 `LLMRouter`，不读提示词，不导入 `services.llm`。
- `thread_id == case_id`。请求体不接收 `thread_id`。服务端写入 `thread_id = case_id`。
- checkpoint 使用 `get_checkpoint_config(case_id)`，再把 `checkpoint_ns` 设为 `sop_exec`。不改 `get_checkpoint_config` 的签名。
- 不修改 `221b-go`、`221b-web`。
- 不修改 `POST /query` 的回显，不修改 QuickQuery、GraphGen、ReportGen 的状态、节点和各自的 `checkpoint_ns`（`""` / `graph_gen` / `report_gen`）。
- 不调用 `propose_finding`。`services/mcp_client.py` 里已有的方法保持不动，SOP 执行路径不引用它。
- 不读不写 `cookbook_domains`、`mem0_memory`、`conversations`。
- 不实现 M7（记忆）和 M9（Chatbot）。不新增记忆节点，不把 SOP 图接到 `/query`。
- 不新增 LLM 客户端，不读写 Redis。`metadata.cache` 写 `"skipped"`。

已有模块直接复用：

| 模块 | M6 用法 |
|---|---|
| `services/mcp_client.py` | `get_case_brief` / `expand_neighborhood` / `trace_funds` / `radix_search`。不改文件 |
| `utils/parallel.py` | 签名保持不变。M6 顺序执行，不调用它 |
| `core/database.py` | `get_db_session()`。只在加载或写入模板时持有会话，MCP 调用期间不持有 |
| `core/checkpointer.py` | `get_checkpointer`、`get_checkpoint_config`。不改函数签名 |
| `api/graph.py` | HTTP 错误映射的参照（与 `api/quick_query.py`、`api/report.py` 同一张表） |
| `nodes/report_gen_nodes.py` | `from_account` 去掉一个 `acct:` 前缀的规则与本规格相同。SOP 自己实现一遍，不从报告节点导入 |

手工演示目标（不写成会失败的测试断言）：Go 门可用时，两步 demo SOP 目标 2–5 秒。不 `sleep` 伪造时延。

---

## 2. 数据表（alembic `001_initial_schema`）

M6 不新增 alembic revision，不给这两张表加列、外键或触发器。`002` 只给 `checkpoints` 加了 `type`，与 SOP 无关。

### 2.1 `sop_templates`（M6 唯一使用的业务表）

| 列 | 类型 | 约束 |
|---|---|---|
| `sop_id` | `TEXT` | 主键 |
| `domain_id` | `TEXT` | `NOT NULL`。普通字符串，不是外键 |
| `sop_name` | `TEXT` | `NOT NULL` |
| `sop_steps` | `JSONB` | `NOT NULL`。JSON 数组，见 §4 |
| `version` | `INTEGER` | `NOT NULL`，默认 `1` |
| `is_active` | `BOOLEAN` | `NOT NULL`，默认 `true` |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL`，默认 `now()` |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL`，默认 `now()`。没有 `ON UPDATE` 触发器 |

索引：`idx_sop_domain (domain_id, is_active)`。

读取规则：

- 按主键加载：`sop_id = :sop_id AND is_active IS TRUE`。
- 无行，或行存在但 `is_active` 为 false：同一种结果，`SOP not found: {sop_id}`。不区分「不存在」和「已停用」。
- `version` 随行返回。M6 不用 version 做选择，不在执行时升版本。
- `domain_id` 不参与 `POST /sop/execute` 的过滤。
- JSONB 经 SQLAlchemy 取回后应已是 `list`。若驱动给出 `str`，只 `json.loads` 一次。

ORM 放在 `models/sop.py`，写法对齐 `models/session.py`：独立 `Base`，表已由 alembic 创建，模型不负责 `create_all`。列名与上表一致。

### 2.2 `cookbook_domains`（本里程碑不访问）

alembic 001 已建表。M6 的 SELECT / INSERT / UPDATE 都不出现这张表，也不计算 embedding。

| 列 | 类型 | 约束 |
|---|---|---|
| `domain_id` | `TEXT` | 主键 |
| `domain_name` | `TEXT` | `NOT NULL` |
| `description` | `TEXT` | `NOT NULL` |
| `example_queries` | `TEXT[]` | `NOT NULL` |
| `priority` | `INTEGER` | `NOT NULL`，默认 `0` |
| `metadata` | `JSONB` | `NOT NULL`，默认 `{}` |
| `embedding` | `vector(1536)` | 可空。`ALTER TABLE` 追加。索引 `idx_domains_embedding` 为 ivfflat cosine，`lists = 50` |

`sop_templates.domain_id` 与 `cookbook_domains.domain_id` 没有外键。创建模板时不检查 domain 是否存在。语义路由、向量检索留在 M6 / M7 / M9 之外。

---

## 3. MCP 契约（对齐 Go 门与 `mcp_client.py`）

工具调用仍是 `POST /mcp` 的 JSON-RPC `tools/call`。结果形状沿用 M5 规格 §2，本文件不重复整份 JSON。SOP 只使用下面的入参名。

委托身份与 QuickQuery 相同，且对同一次 HTTP 请求的每一步使用同一组值：

| 来源 | 传入 `MCPClient` 的关键字 |
|---|---|
| `user_id`（默认 `analyst_david`） | `sub` |
| `tenant`（默认 `bank-hk-01`） | `tenant` |
| 本次请求新生成的 UUID | `run_id` |

`roles` 与 `act` 继续用 `MCPClient` 默认值（`analyst`、`agent-sim`）。请求体不接收 delegation token。`case_id` 用请求里的案件 id，覆盖参数包里的同名键（§5）。

`execute_steps` 为一个节点创建一个 `MCPClient`，顺序调用各步，在 `finally` 里 `aclose()`。测试通过 `nodes/sop_nodes.py` 自己的 `set_mcp_client_factory` / `reset_mcp_client_factory` 注入。该工厂与 QuickQuery、GraphGen、ReportGen 的工厂互不覆盖。

### 3.1 允许的工具

| 规范 skill | 客户端方法 | 发给 Go 的参数 |
|---|---|---|
| `get_case_brief` | `get_case_brief(case_id, **ctx)` | 只有 `case_id` |
| `expand_neighborhood` | `expand_neighborhood(case_id, *, node_id=None, max_hops=None, **ctx)` | `case_id`；有值才带 `node_id`、`max_hops` |
| `trace_funds` | `trace_funds(case_id, from_account, since, until, *, to_account=None, min_amount_minor=None, max_hops=None, max_paths=None, **ctx)` | 必填 `case_id`、`from_account`、`since`、`until` |
| `radix_search` | `radix_search(case_id, name, kinds, *, name_lang=None, **ctx)` | 必填 `case_id`、`name`、`kinds` |

`expand_neighborhood` 使用 `node_id` 与 `max_hops`。不使用 `account_ids`、`depth`、`source`、`target`。省略 `node_id` 时由 Go 决定中心（当前门：未传则用案件成员第一项）。SOP 不从 brief 里猜种子，也不把 `node_id` 改写成 `from_account`。

`trace_funds` 使用 `from_account`、`since`、`until`。不使用 `source_account`、`currency`、`account_id`。Go 把币种固定为 HKD，schema 没有 `currency` 入参。

`from_account` 与可选的 `to_account` 只做这一条规范化，且只做一次：字符串以 `acct:` 开头时去掉这个前缀，余下部分原样发送。`node-acct-...` 这类 id 不去前缀。`node_id` 永不去前缀。

数值边界与 M5 相同，在调用 MCP 之前检查：

| 工具 | 规则 |
|---|---|
| `expand_neighborhood.max_hops` | 省略则不传（Go 默认 1）。传入时必须是整数且在 1..3。不发送 `0` |
| `trace_funds.max_hops` | 省略则不传（Go 默认 4）。传入时 1..6 |
| `trace_funds.max_paths` | 省略则不传（Go 默认 10）。传入时 1..20 |
| `trace_funds` 时间窗 | `since` / `until` 为 RFC3339，`until > since`，`until - since <= 31 天`。等于 31 天允许 |
| `min_amount_minor` | 省略或 `>= 0` 的整数 |

`bool` 不是整数。`true` / `false` 不能通过 `max_hops`、`max_paths`、`min_amount_minor`。

### 3.2 `propose_finding`

模板、请求参数、技能表里出现 `propose_finding` 时，在 `load_sop` 判定模板非法，HTTP 400，`detail` 为 `skill not allowed: propose_finding`。不发起 MCP 调用。

M6 不删除 `MCPClient.propose_finding`。后续里程碑若要使用它，不在本规格内。

---

## 4. `sop_steps` JSON

`sop_steps` 是非空 JSON 数组。空数组、对象、字符串都非法。

每个元素是对象，只允许这些键：

| 键 | 类型 | 必须 | 说明 |
|---|---|---|---|
| `skill` | string | 是 | 见 §5。加载后改写成规范名 |
| `params` | object | 否 | 默认 `{}`。步骤默认参数 |
| `stop_on_error` | bool | 否 | 默认 `false` |
| `depends_on` | int 数组 | 否 | P1 字段。M6 只做静态检查，不改变执行顺序 |

其他键：`unknown step field: {name}`。

`depends_on` 的静态检查（加载时，执行前）：

- 省略或空数组：无依赖声明。
- 每个元素是整数，列表内不重复。
- 每个下标属于 `[0, len(sop_steps))`，并且严格小于当前步骤下标（不能指向自己或后面的步骤）。
- 违反时整份模板非法：`depends_on must reference an earlier step`。
- 通过检查后，M6 仍按数组下标从 0 到 n-1 顺序执行。不建并行波次，不调用 `parallel_mcp_calls`。
- 因此模板若写了 `depends_on`，依赖步骤必须已经排在更小的下标上，数组顺序就是依赖顺序。并行调度不在 M6。

别名：只接受 `brief`，加载时改写为 `get_case_brief`。其余 skill 必须与 §5 规范名完全一致。不接受 `expand`、`trace`、`source_account` 这一类旧名。

模板非法（skill、字段、`depends_on`、步骤 `params` 类型或步骤 `params` 里的未知键）在 `load_sop` 失败，不进入 MCP。

---

## 5. 技能映射与参数合并

### 5.1 映射表

| 模板 `skill` | 规范名 | MCP 方法 | 合并后必填 | 可选参数 |
|---|---|---|---|---|
| `get_case_brief` 或 `brief` | `get_case_brief` | `get_case_brief` | `case_id` | 无 |
| `expand_neighborhood` | `expand_neighborhood` | `expand_neighborhood` | `case_id` | `node_id`、`max_hops` |
| `trace_funds` | `trace_funds` | `trace_funds` | `case_id`、`from_account`、`since`、`until` | `to_account`、`min_amount_minor`、`max_hops`、`max_paths` |
| `radix_search` | `radix_search` | `radix_search` | `case_id`、`name`、`kinds` | `name_lang` |
| `propose_finding` | — | 不调用 | — | — |
| 其他字符串 | — | 不调用 | — | — |

`kinds` 必须是非空字符串数组。`name` 必须是非空字符串。

步骤 `params` 里出现该 skill 允许列表以外的键（含 `sub`、`tenant`、`run_id`、`roles`、`act`、`delegation_token`、`account_ids`、`source_account`、`currency`）：`unknown param for {skill}: {key}`，整份模板在加载时失败。

`case_id` 允许出现在步骤 `params` 或请求 `params` 里，随后被请求的案件 id 覆盖。它不是未知键。

### 5.2 合并顺序

对每一个步骤，在调用前构造参数，后者覆盖前者：

1. 复制 `step.params`（缺省为 `{}`）。
2. 盖上请求体 `params`。同名键以请求为准。
3. 写入 `case_id =` 请求的 `case_id`。这一步最后发生，请求或步骤里的 `case_id` 不能把工具指到别的案件。
4. 丢掉值为 JSON `null` 的键。请求里的 `null` 不擦掉步骤里已有的非空值：先去掉两边的 `null`，再按 1→2→3 覆盖。
5. 只把该 skill 允许的键交给客户端。`case_id` 作为案件参数。`sub` / `tenant` / `run_id` 来自 state，不来自 `params`。
6. 做 §3.1 的类型、范围、时间和 `acct:` 规范化。
7. 缺必填键时不调用 MCP。`trace_funds` 缺 `from_account` 或 `since` 或 `until` 的原文是 `trace requires from_account, since, and until`。

请求 `params` 是一份字典，会盖到每一个步骤上。两个步骤都接受的键（例如 `max_hops`）会被写成同一个值，再按各自工具的范围检查。demo 因此把 `max_hops` 放在 trace 步骤的 `params` 里，请求体不带 `max_hops`。

请求 `params` 的键必须落在「全部步骤允许键的并集」里（并集含 `case_id`）。哪个步骤都用不到的键：`unknown param: {key}`，在任何 MCP 调用之前失败。只被其中一个步骤接受的键，对其他步骤忽略。

校验失败的英文 `detail` 与 M5 相同，测试按原文断言：

| 条件 | detail |
|---|---|
| trace 缺 `from_account` 或 `since` 或 `until` | `trace requires from_account, since, and until` |
| `since` / `until` 不是 RFC3339 | `since and until must be RFC3339` |
| `until <= since` | `until must be after since` |
| 窗口长于 31 天 | `trace window exceeds 31 days` |
| trace `max_hops` 不在 1..6 | `trace.max_hops must be between 1 and 6` |
| `max_paths` 不在 1..20 | `trace.max_paths must be between 1 and 20` |
| `min_amount_minor < 0` | `min_amount_minor must be >= 0` |
| expand `max_hops` 不在 1..3 | `max_hops must be between 1 and 3` |
| 非整数（含 bool） | 上表中对应的那一条范围或类型错误 |

纯函数放在 `services/sop_schema.py`（校验、合并、投影、`acct:` 规范化、状态汇总）。节点只调用这些函数。单测直接测函数，不编译图。

### 5.3 合并例子

步骤 `params`：`{"max_hops": 4, "from_account": "OLD"}`  
请求 `params`：`{"from_account": "acct:6220001", "since": "2024-06-01T00:00:00Z", "until": "2024-06-15T00:00:00Z", "case_id": "other-case"}`  
请求 `case_id`：`case-hk-001`  
skill：`trace_funds`

投影结果：

```json
{
  "case_id": "case-hk-001",
  "from_account": "6220001",
  "since": "2024-06-01T00:00:00Z",
  "until": "2024-06-15T00:00:00Z",
  "max_hops": 4
}
```

`from_account` 以请求为准，并去掉一个 `acct:`。`case_id` 以请求案件为准。`max_hops` 留在步骤上，因为请求没有这个键。

---

## 6. 状态

扩展 `models/states.py` 里已有的 `SOPExecutionState`。保持 `total=False`。节点返回变更字段，不回写整份 state。

`QuickQueryState`、`GraphGenState`、`ReportGenerationState`、`ChatbotState` 不改。

Checkpoint 合并会保留未传入的旧键。每个 HTTP 请求的初始 state 必须显式写下表输出键，避免同一 `case_id` 上一次 SOP 运行残留。

| 字段 | 类型 | 角色 |
|---|---|---|
| `case_id` | `str` | 输入 |
| `thread_id` | `str` | 输入，等于 `case_id` |
| `sub` | `str` | 委托 `sub`，来自 `user_id` |
| `tenant` | `str` | 委托 `tenant` |
| `run_id` | `str` | 每次 HTTP 请求新的 UUID，各步共用 |
| `sop_id` | `str` | 输入 |
| `params` | `dict` | 请求级参数，默认 `{}` |
| `domain_id` | `str \| None` | `load_sop` 写出 |
| `sop_name` | `str \| None` | `load_sop` 写出 |
| `version` | `int \| None` | `load_sop` 写出 |
| `sop_steps` | `list \| None` | 规范化之后的步骤 |
| `current_step` | `int` | 已写入 `step_results` 的条数。加载失败时为 `0` |
| `step_results` | `list` | 见 §8.1。初始 `[]` |
| `completed_steps` | `int` | `status == "success"` 的步数 |
| `total_steps` | `int` | `len(sop_steps)`，加载失败时为 `0` |
| `final_output` | `Any \| None` | 最后一条成功步骤的 `result`。没有成功步骤时为 `None` |
| `status` | `str` | `pending`、`loaded`、`completed`、`partial`、`failed` |
| `error` | `str \| None` | 仅 `failed` 时非空。`completed` 与 `partial` 必须为 `None` |
| `error_type` | `str \| None` | 仅 `failed` 时为分类名，供 HTTP 映射。成功与部分成功为 `None` |
| `metadata` | `dict` | 初始 `{"cache": "skipped"}`。节点可写 `latency_ms` |

`status` 取值：

| 值 | 何时写入 |
|---|---|
| `pending` | API 初始 state |
| `loaded` | 模板合法且已写入 `sop_steps` |
| `completed` | 每一步都是 `success` |
| `partial` | 至少一步 `success`，且至少一步 `failed` 或 `skipped` |
| `failed` | 加载失败，或没有任何 `success` |

节点名不要用 `sop_steps`：这个键已经在 state 上。图的节点名是 `load_sop` 与 `execute_steps`。

---

## 7. 图

文件：`graphs/sop_execution_graph.py`。

拓扑固定为两条无条件边：

```text
START → load_sop → execute_steps → END
```

```python
workflow.set_entry_point("load_sop")
workflow.add_edge("load_sop", "execute_steps")
workflow.add_edge("execute_steps", END)
```

不增加条件边，不加第三个节点。`load_sop` 失败时仍会进入 `execute_steps`。`execute_steps` 看到 `status == "failed"` 或 `error` 非空时立刻返回空更新，不创建 `MCPClient`。

编译方式对齐 `graphs/quick_query_graph.py`：

- `build_sop_execution_graph()`
- `get_compiled_sop_execution_graph()`：懒加载单例，`compile(checkpointer=await get_checkpointer())`
- `compile_sop_execution_graph_for_tests(checkpointer)`
- `dispose_compiled_sop_execution_graph()`

`agent.py` 的 lifespan 先释放 SOP 编译缓存，再按现有顺序释放 Report、GraphGen、QuickQuery、checkpointer、engine。`tests/conftest.py` 的 `dispose_agent_async_resources` 同时清掉 SOP 图的模块级 `_compiled`。

每次请求的 config：

```python
config = get_checkpoint_config(case_id)
config["configurable"]["checkpoint_ns"] = "sop_exec"
```

同一 `case_id` 的 QuickQuery（空命名空间）、`graph_gen`、`report_gen` 与 `sop_exec` 分属不同 checkpoint 行。M6 不加跨请求锁。

### 7.1 `load_sop`

1. 用 `get_db_session()` 按 §2.1 读一行。会话在返回节点更新前结束。
2. 没有可用行：`status=failed`，`error_type=SOPNotFoundError`，`error=SOP not found: {sop_id}`，`sop_steps=None`，`step_results=[]`。
3. 有行：用 §4、§5 校验 `sop_steps`，并把请求 `params` 的未知键一并检查。失败：`status=failed`，`error_type` 为 `SOPSchemaError`（模板）或 `SOPParamError`（请求参数或步骤参数），`error` 为 §4 / §5 的英文句子。
4. 通过：写入 `domain_id`、`sop_name`、`version`、规范化 `sop_steps`、`total_steps`、`status=loaded`、`error=None`、`error_type=None`。

数据库连接失败等异常不吞掉，交给 API 映射为 503。

### 7.2 `execute_steps`

加载已失败时返回 `{}`。

否则按数组顺序处理每一步：

1. 合并并投影参数（§5）。这一步的参数不合法：该步 `failed`，`error_type=SOPParamError`，`error` 为对应英文句子，不调用 MCP。
2. 参数合法：调用映射表中的方法。异常记入该步，不向外抛。`error` 形如 `{ClassName}: {message}`，`error_type` 为异常类名（`MCPTransportError`、`MCPToolError`、`MCPAuthError` 等）。
3. 该步 `stop_on_error` 为 true 且本步 `failed`：后面的步骤写入 `skipped`（`result=None`，`error=None`，`error_type=None`），然后停止。
4. `stop_on_error` 为 false：继续下一步。P0 没有「依赖未满足则跳过」。跳过只来自 `stop_on_error`。

写完 `step_results` 后汇总 `status`、`completed_steps`、`current_step`、`final_output`。`completed` 与 `partial` 把 `error` 和 `error_type` 写成 `None`。`failed` 时 `error` / `error_type` 取第一条 `failed` 步骤的值（跳过的步骤不参与）。

`metadata` 在副本上更新，保留 `cache=skipped`，并写本节点 `latency_ms`。

`trace_funds` 的返回值原样放进 `result`。执行器不把路径解释成同一笔资金。固定说明由 API 在 200 响应里附上，见 §9.1。

---

## 8. 失败语义

### 8.1 步骤记录

`step_results` 的每一项：

```json
{
  "step_index": 1,
  "skill": "trace_funds",
  "status": "failed",
  "params": {
    "case_id": "case-hk-001",
    "from_account": "6220001",
    "since": "2024-06-01T00:00:00Z",
    "until": "2024-06-15T00:00:00Z",
    "max_hops": 4
  },
  "result": null,
  "error": "MCPToolError: case missing",
  "error_type": "MCPToolError"
}
```

| `status` | 含义 |
|---|---|
| `success` | MCP 返回了对象。`error` 与 `error_type` 为 `null`。`params` 是实际发出的投影（已规范化） |
| `failed` | 参数不合法或 MCP 抛错。`result` 为 `null` |
| `skipped` | 因前面某步 `stop_on_error` 而未执行。`params`、`result`、`error`、`error_type` 都为 `null` |

`params` 用于断言没有发出 `source_account`、`account_ids`、`currency`。

### 8.2 `stop_on_error`、`partial`、`failed`

默认 `stop_on_error` 为 false：失败步骤之后的步骤继续执行。

| 步骤结局 | 图 `status` | HTTP |
|---|---|---|
| 全部 `success` | `completed` | 200，`error` 为 `null` |
| 至少一步 `success`，且存在 `failed` 或 `skipped` | `partial` | 200，`error` 为 `null`。失败细节只在 `step_results` |
| 一步都没有 `success`（含加载失败、第一步失败后停止） | `failed` | 不返回 200。状态码见 §8.3。响应体只有 FastAPI 的 `detail` |

demo 两步都设 `stop_on_error: true`，因此：

- brief 失败：不调用 `trace_funds`，trace 步骤为 `skipped`，图状态 `failed`。
- brief 成功且 trace 失败：图状态 `partial`，HTTP 200，`completed_steps == 1`。
- 两步成功：`completed`。

`partial` 不是 HTTP 错误。这与 M5 ReportGen「部分 MCP 失败仍 200」一致。GraphGen 在全部种子失败时写 `error` 并返回 502；SOP 在零成功时同样走非 200。

### 8.3 HTTP 状态码

Pydantic 缺字段或空 `sop_id` / `case_id` 为 422。

图正常返回后：

| 条件 | HTTP | `detail` |
|---|---|---|
| `status` 为 `completed` 或 `partial` | 200 | 无。正文见 §9.1，`error` 为 `null` |
| `failed` 且 `error_type == SOPNotFoundError` | 404 | `error` 原文 |
| `failed` 且 `error_type` 为 `SOPSchemaError` 或 `SOPParamError` | 400 | `error` 原文 |
| `failed` 且 `error_type == MCPTransportError` | 504 | `error` 原文 |
| `failed` 且 `error_type` 为其他 `MCPError` 子类名（`MCPAuthError`、`MCPHTTPError`、`MCPToolError`、`MCPToolNotFound`、`MCPRPCError`、`MCPProtocolError`、`MCPResultNotJSON`、`MCPError`） | 502 | `error` 原文 |
| `failed` 且 `error_type` 无法归类 | 502 | `error` 原文 |

图抛出异常时，与 M5 相同：

| 情况 | HTTP |
|---|---|
| 逃出节点的 `MCPTransportError` | 504 |
| 逃出节点的 `MCPAuthError`、`MCPHTTPError`、其他 `MCPError` | 502 |
| 其他未捕获异常（含数据库不可用） | 503，`detail` 为 `SOP unavailable: {exc}` |

M6 的步骤循环会捕获 MCP 异常并写入 `error_type`，因此 504 / 502 通常来自 `failed` 汇总，而不是逃出节点。两种路径的状态码表保持一致。`partial` 不因为某步是 `MCPTransportError` 而变成 504。

200 的正文不带顶层 `error` 字符串。失败不返回 200 再加 `error` 字段。

---

## 9. API

路由文件 `api/sop.py`，在 `agent.py` 注册。身份默认值与 QuickQuery 相同。

### 9.1 `POST /sop/execute`（必须）

请求：

```json
{
  "sop_id": "sop_fund_trace_basic",
  "case_id": "case-hk-001",
  "user_id": "analyst_david",
  "tenant": "bank-hk-01",
  "params": {
    "from_account": "6220001",
    "since": "2024-06-01T00:00:00Z",
    "until": "2024-06-15T00:00:00Z"
  }
}
```

`params` 默认 `{}`。没有 `thread_id`。服务端生成 `run_id`，并把初始 state 里 §6 的输出键全部写上。

200 响应：

```json
{
  "sop_id": "sop_fund_trace_basic",
  "case_id": "case-hk-001",
  "thread_id": "case-hk-001",
  "run_id": "7c1e0b2a-0000-4000-8000-000000000000",
  "domain_id": "fund_trace",
  "sop_name": "资金轨迹两步",
  "version": 1,
  "status": "completed",
  "completed_steps": 2,
  "total_steps": 2,
  "current_step": 2,
  "step_results": [],
  "final_output": {"paths": [], "truncated": false},
  "disclaimer": "trace_funds 是带跳数上限的时间单调游走，不能写成同一笔资金的证明。",
  "error": null,
  "elapsed_ms": 120
}
```

`thread_id` 等于 `case_id`。`elapsed_ms` 为整数毫秒。`run_id` 等于这次请求写入 state 的值。

`disclaimer`：规范化后的 `sop_steps` 里存在 `trace_funds` 时，值为下面这一句，与 M5 提示词中的句子相同；否则为 `null`。`partial` 同样返回这句。不要改写措辞。

```text
trace_funds 是带跳数上限的时间单调游走，不能写成同一笔资金的证明。
```

`final_output` 是最后一条成功步骤的工具 JSON。两步 demo 全部成功时，它是 `trace_funds` 的 `{paths, truncated}`。brief 成功而 trace 失败时，它是 brief 对象，且 `status` 为 `partial`。

### 9.2 模板接口（可选）

未实现这些路由不影响 `POST /sop/execute` 的验收。demo 种子用 SQL 写入（§10）。实现时遵守下面的契约，并复用 §4 的校验。

`POST /sop/templates` 请求：

```json
{
  "sop_id": "sop_fund_trace_basic",
  "domain_id": "fund_trace",
  "sop_name": "资金轨迹两步",
  "sop_steps": []
}
```

`sop_id` 可省略。省略时服务端生成 `sop_` 加 12 位十六进制。`version` 写 1，`is_active` 写 true。不读取 `cookbook_domains`。

| 结果 | HTTP |
|---|---|
| 写入成功 | 201，正文含 `sop_id`、`domain_id`、`sop_name`、`version`、`is_active` |
| `sop_id` 已存在 | 409，`detail` 为 `sop_id already exists` |
| `sop_steps` 非法 | 400，`detail` 与 §4 / §5 相同 |
| 缺 `domain_id` 或 `sop_name` | 422 |

`GET /sop/templates?domain_id=fund_trace`：只返回 `is_active` 为 true 的行，`created_at DESC`。正文是 `{domain_id, templates: [{sop_id, sop_name, version, created_at}]}`，列表项不含 `sop_steps`。缺 `domain_id` 为 422。

`GET /sop/templates/{sop_id}`：活动行的全部业务字段，含 `sop_steps`。无活动行时 404，`detail` 为 `SOP not found: {sop_id}`。

M6 没有更新、停用、删除接口。

---

## 10. Demo 种子 SOP

文件：`221b-ai-agent/deploy/db/sop-seed.sql`。不改 `deploy/db/agent-seed.sql`（那份脚本的表不是 alembic 001）。不把种子写进 alembic。

种子是两步资金轨迹：第一步 brief（`get_case_brief`），第二步 `trace_funds`。账户和时间由执行请求的 `params` 提供，模板可对多案复用。`depends_on: [0]` 只声明「trace 依赖 brief」；M6 按数组顺序执行，效果与该声明一致。

```sql
INSERT INTO sop_templates (
    sop_id, domain_id, sop_name, sop_steps, version, is_active
) VALUES (
    'sop_fund_trace_basic',
    'fund_trace',
    '资金轨迹两步',
    '[
      {
        "skill": "get_case_brief",
        "params": {},
        "stop_on_error": true
      },
      {
        "skill": "trace_funds",
        "params": {"max_hops": 4, "max_paths": 10},
        "stop_on_error": true,
        "depends_on": [0]
      }
    ]'::jsonb,
    1,
    true
)
ON CONFLICT (sop_id) DO UPDATE SET
    domain_id = EXCLUDED.domain_id,
    sop_name = EXCLUDED.sop_name,
    sop_steps = EXCLUDED.sop_steps,
    version = EXCLUDED.version,
    is_active = EXCLUDED.is_active,
    updated_at = now();
```

对应的执行请求即 §9.1 的 JSON。`from_account` 是账户号。`acct:6220001` 会在投影时变成 `6220001`。`node-acct-case-hk-012-001` 这种图节点 id 不是 `acct:` 前缀，会原样发给 Go；对不上成员时工具失败，SOP 记该步失败，不猜测前缀。

`domain_id = fund_trace` 不要求 `cookbook_domains` 里有同名行。

这条轨迹只覆盖 Go 固定的 HKD `transacted` 边。响应里的 `disclaimer` 必须出现，因为模板含 `trace_funds`。

---

## 11. 测试矩阵

命令与现有门禁一致：

```bash
cd 221b-ai-agent && .venv/bin/pytest -q -m unit
cd 221b-ai-agent && .venv/bin/pytest -q
```

`pytest -m unit` 不连 Docker、不连 Go、不读真实 API key。集成测试在 `:8100` 不可达时 `pytest.skip`。e2e 在 `:8100` 或 Agent PG `:5433` 不可达时 skip。默认 `pytest` 在端口关闭时仍应通过。

### 11.1 单元：mock MCP，无 Go

| 文件 | 用例 |
|---|---|
| `tests/unit/test_sop_schema.py` | 合并顺序：请求覆盖步骤，`case_id` 最后覆盖；`acct:` 只去掉一次；`null` 不擦掉步骤默认值；`brief` 规范成 `get_case_brief`；`propose_finding`、`source_account`、`account_ids`、`currency` 被拒绝；`depends_on` 指向自身或后继步骤被拒绝；空 `sop_steps` 被拒绝；bool 不能当 `max_hops`；31 天窗口的边界与 M5 英文 detail 一致 |
| `tests/unit/test_sop_nodes.py` | mock 工厂。demo 两步：kwargs 里 brief 只有 `case_id` 加委托字段；trace 含 `from_account`、`since`、`until`，且没有 `source_account`。expand 步骤的 kwargs 只有 `node_id` 与 `max_hops`（外加 `case_id` 与委托字段）。`stop_on_error: true` 且第一步失败时，第二步不调用，状态 `failed`，第二步 `skipped`。第一步成功、第二步抛 `MCPToolError` 时状态 `partial`，`error is None`。`stop_on_error: false` 时后面的步骤仍调用。带 `depends_on: [0]` 时仍是数组顺序。工厂与 QuickQuery / GraphGen / ReportGen 互不覆盖。`services.llm.router.LLMRouter.call_with_fallback` 被替换成会失败的桩时，节点仍能跑完 |
| `tests/unit/test_sop_api.py` | `TestClient` 加 mock 图。响应 `thread_id == case_id`；config `checkpoint_ns == sop_exec`。404 / 400 / 502 / 504 的 `detail` 来自 §8.3。`partial` 与 `completed` 为 200 且 `error is None`。`POST /query` 仍为 `{"result":"Received: ..."}` |

图编译测试使用 `MemorySaver` 与 `compile_sop_execution_graph_for_tests`，放在 unit，不标 `integration`。断言 config：`thread_id` 等于 `case_id`，`checkpoint_ns` 为 `sop_exec`，且与 `graph_gen` / `report_gen` 不同。

可选模板路由若已注册：另测 201、409 `sop_id already exists`、非法 `sop_steps` 的 400。未注册时不要求这些用例。

### 11.2 集成：真实 MCP `:8100`

文件：`tests/integration/test_sop_execution_graph.py`。标记 `integration`。

- `:8100` 不通则 skip。不要求 `:5433`。不走 HTTP。
- 直接调用 `execute_steps`（或对已写入合法 `sop_steps` 的 state 做 `ainvoke`），模板用 §10 的两步，不读数据库。
- 案件 id 取 `MCP_TEST_CASE_ID`，缺省 `case-hk-012`。`from_account`、`since`、`until` 用环境变量覆盖，缺省为 §9.1 的示例值。
- 断言第一步 skill 为 `get_case_brief`，第二步为 `trace_funds`。成功的 trace `result` 含 `paths` 与 `truncated`。Go 返回工具错误时，该步 `error_type` 为 `MCPToolError`（或当前客户端映射出的 `MCPError` 子类），测试仍然通过。
- 断言调用序列里没有 `propose_finding`。

### 11.3 e2e：`TestClient`

文件：`tests/e2e/test_sop_api.py`。标记 `e2e`。

- `:8100` 与 `:5433` 缺一则 skip。
- 测试自己插入 §10 的模板（SQL `ON CONFLICT` 即可），再 `POST /sop/execute`。不依赖可选的 `POST /sop/templates`。
- 不注入 LLM。路径上若调用了 `call_with_fallback`，用例失败。
- 200 时：`thread_id == case_id`，`status` 为 `completed` 或 `partial`，`error is None`，两步 skill 顺序为 `get_case_brief`、`trace_funds`，`disclaimer` 为 §9.1 的固定句。
- brief 成功且 trace 工具失败：允许 `partial`。
- 503 / 504 / 502 且案件或门不可用：skip，并带上响应文本。400 / 404 视为模板或契约错误，测试失败。
- 同一进程内 `POST /query` 仍为回显。

---

## 12. 实现文件

| 路径 | 动作 |
|---|---|
| `models/states.py` | 只扩展 `SOPExecutionState` |
| `models/sop.py` | 新增 ORM，映射 §2.1 |
| `services/sop_schema.py` | 新增，纯函数 |
| `services/sop_service.py` | 新增，按 `sop_id` 加载；可选的创建与列表 |
| `nodes/sop_nodes.py` | 新增，`load_sop`、`execute_steps`、MCP 工厂 |
| `graphs/sop_execution_graph.py` | 新增 |
| `api/sop.py` | 新增，至少 `POST /sop/execute` |
| `agent.py` | 注册路由；lifespan 释放 SOP 编译图 |
| `tests/conftest.py` | `dispose_agent_async_resources` 清掉 SOP 单例 |
| `deploy/db/sop-seed.sql` | 新增 §10 |
| `services/mcp_client.py` | 不改 |
| `utils/parallel.py` | 不改 |
| `services/llm/**` | 不改 |
| `core/checkpointer.py` | 不改 |

不新增：`services/memory_service.py`、`services/cache_service.py`、Chatbot 图、cookbook 检索、embedding 写入。

### 12.1 验收

- 图只有 `load_sop` → `execute_steps` → END。
- 运行时 LLM 调用次数为 0。
- `thread_id == case_id`，且 SOP 的 `checkpoint_ns` 为 `sop_exec`。
- expand 的工具参数只有 `node_id` 与 `max_hops`（加 `case_id`）。trace 的必填参数是 `from_account`、`since`、`until`。
- 模板或请求中的 `propose_finding` 得到 400，且 MCP 客户端的该方法未被调用。
- `stop_on_error`、`partial`（200）、`failed`（§8.3 的 400 / 404 / 502 / 504）与单测一致。
- 执行只读 `sop_templates`。代码路径不出现 `cookbook_domains`。
- `POST /query` 与已有 M4 / M5 路由行为不变。
- `221b-go` 与 `221b-web` 无 diff。

---

## 13. 与旧 M6 草稿的对照

| 旧草稿 | 本规格 |
|---|---|
| `expand_neighborhood` 的 `account_ids` | `node_id` 与 `max_hops` |
| `trace_funds` 的 `source_account`，且可缺时间 | 必填 `from_account`、`since`、`until` |
| 失败步骤后仍可能调用 `propose_finding` | 该 skill 在加载阶段拒绝，运行时不调用 |
| 任意失败都 HTTP 500 | 对齐 M5：传输 504，其他 MCP 502，模板/参数 400，找不到 404，部分成功 200 |
| `status=failed` 仍可能把正文返回给客户端 | 非 200 只有 `detail`。`partial` 才在 200 正文里带步骤错误 |
| 图在导入时 `compile()`，无 checkpoint | 懒加载 `AsyncPostgresSaver`，`checkpoint_ns=sop_exec` |
| 请求 `params` 与步骤 `params` 的覆盖顺序未定义清楚 | 步骤 < 请求 < 请求 `case_id` |
| `depends_on` 缺失，执行器自行并行 | 字段可选。M6 校验后按数组顺序执行 |
| 读写 domain 向量表以选择 SOP | 只按 `sop_id` 读 `sop_templates` |
| 执行路径上合成报告或调用 LLM | 零 LLM。`final_output` 是最后一条成功工具结果 |
