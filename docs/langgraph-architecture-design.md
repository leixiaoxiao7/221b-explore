# 221b-AI-Agent LangGraph 架构设计方案 v1.0

## 🎯 设计目标

构建一个**高效、精准、可扩展**的 AI Agent 系统，支持：
- 🎯 **高精度意图识别与路由**（多级路由策略）
- 🧠 **多层记忆系统**（短期/中期/长期记忆）
- 🌍 **多语言处理**（中文/英文/泰语）
- 📚 **动态+静态 SOP 三级降级**
- 🔍 **RAG 知识库兜底**
- 🕸️ **知识图谱解读与渲染**
- 📊 **案件分析与推理**
- 🔗 **资金链路追踪**
- 🛡️ **安全防护与证据引用校验**

---

## 🏗️ 核心架构理念

### 1. 分层解耦设计
```
输入层 (Ingestion) → 预处理层 (Pre-Processing) → 路由层 (Routing) 
→ 编排层 (Orchestration) → 推理层 (Reasoning) → 输出层 (Output)
```

### 2. 状态机驱动
- **AgentState** 作为唯一真相源（Single Source of Truth）
- 每个节点纯函数式，只读取和修改 state
- 支持 checkpoint 断点续跑

### 3. 容错优先
- MCP 调用失败不崩溃整个 Graph
- SOP 三级降级保证总能执行
- 部分工具失败记录错误继续运行

---

## 📊 LangGraph 完整节点架构

```mermaid
flowchart TD
    START([START]) --> INGEST[Ingestion Node]
    
    subgraph "🔍 预处理层 Pre-Processing"
        INGEST --> LANG[Language Detection Node]
        LANG --> INTENT[Intent Recognition Node]
        INTENT --> ENTITY[Entity Extraction Node]
        ENTITY --> ATTACH[Attachment Parser Node]
        ATTACH --> MEM_RECALL[Memory Recall Node]
    end
    
    subgraph "🎯 路由层 Routing"
        MEM_RECALL --> ROUTE_L1[L1: Rule-Based Router]
        ROUTE_L1 -->|高置信度| ROUTE_OUT[Route Decision]
        ROUTE_L1 -->|低置信度| ROUTE_L2[L2: Semantic Vector Router]
        ROUTE_L2 -->|匹配domain| ROUTE_OUT
        ROUTE_L2 -->|仍未匹配| ROUTE_L3[L3: LLM Deep Router]
        ROUTE_L3 --> ROUTE_OUT
    end
    
    subgraph "📋 SOP加载层 SOP Loading"
        ROUTE_OUT --> SOP_L1[L1: Load Dynamic SOP]
        SOP_L1 -->|命中| SOP_OUT[SOP Ready]
        SOP_L1 -->|未命中| SOP_L2[L2: RAG Retrieve SOP]
        SOP_L2 -->|检索到| SOP_SYNTH[LLM Synthesize SOP]
        SOP_L2 -->|检索失败| SOP_L3[L3: Global ReAct Fallback]
        SOP_SYNTH --> SOP_VALIDATE[Schema Validation]
        SOP_VALIDATE -->|通过| SOP_OUT
        SOP_VALIDATE -->|失败| SOP_L3
        SOP_L3 --> SOP_OUT
    end
    
    subgraph "🔧 工具编排层 Tool Orchestration"
        SOP_OUT --> MCP_PLAN[MCP Orchestrator Planner]
        MCP_PLAN --> MCP_EXEC[MCP Executor Node]
        MCP_EXEC -->|并行调用| MCP_BRIEF[get_case_brief]
        MCP_EXEC -->|并行调用| MCP_EXPAND[expand_neighborhood]
        MCP_EXEC -->|并行调用| MCP_TRACE[trace_funds]
        MCP_EXEC -->|并行调用| MCP_RADIX[radix_search]
        MCP_BRIEF --> MCP_MERGE[Results Merger]
        MCP_EXPAND --> MCP_MERGE
        MCP_TRACE --> MCP_MERGE
        MCP_RADIX --> MCP_MERGE
    end
    
    subgraph "🧠 推理层 Reasoning"
        MCP_MERGE --> KB_SWITCH{RAG Enabled?}
        KB_SWITCH -->|Yes| KB_RETRIEVE[KB Retrieval Node]
        KB_SWITCH -->|No| GRAPH_INTERP[Graph Interpretation Node]
        KB_RETRIEVE --> GRAPH_INTERP
        GRAPH_INTERP --> REASON_PLAN[Reasoning Planner]
        REASON_PLAN --> REASON_EXEC[Reasoning Executor]
        REASON_EXEC --> FUND_ANALYSIS[Fund Path Analysis]
        REASON_EXEC --> RISK_SCORING[Risk Scoring]
        REASON_EXEC --> PATTERN_MATCH[Pattern Matching]
        FUND_ANALYSIS --> REASON_MERGE[Reasoning Merger]
        RISK_SCORING --> REASON_MERGE
        PATTERN_MATCH --> REASON_MERGE
    end
    
    subgraph "✅ 输出层 Output & Safety"
        REASON_MERGE --> SAFETY[Safety Guard Node]
        SAFETY --> EVIDENCE_CHECK[Evidence Citation Check]
        EVIDENCE_CHECK --> LANG_REWRITE[Multi-Language Rewriter]
        LANG_REWRITE --> REPORT_GEN[Report Generator]
    end
    
    subgraph "💾 持久化层 Persistence"
        REPORT_GEN --> MEM_DIGEST[Memory Digest Node]
        MEM_DIGEST --> MEM_EXTRACT[Long-Term Memory Extraction]
        MEM_EXTRACT --> MEM_DEDUP[Memory Dedup & Conflict Resolution]
        MEM_DEDUP --> EXPORT_SWITCH{Export Report?}
        EXPORT_SWITCH -->|Yes| EXPORT[Export Report Node]
        EXPORT_SWITCH -->|No| PERSIST[Persist All Node]
        EXPORT --> PERSIST
    end
    
    PERSIST --> END([END])
    
    style START fill:#4CAF50
    style END fill:#F44336
    style ROUTE_OUT fill:#FF9800
    style SOP_OUT fill:#2196F3
    style REASON_MERGE fill:#9C27B0
    style SAFETY fill:#E91E63
```

---

## 🗂️ AgentState 完整定义

```python
from typing import TypedDict, Literal, Optional, List, Dict, Any
from langchain_core.messages import BaseMessage

class AgentState(TypedDict):
    """221b-AI-Agent 完整状态定义"""
    
    # ==================== 会话元数据 ====================
    session_id: str                    # 会话ID
    thread_id: str                     # LangGraph线程ID (= case_id)
    case_id: str                       # 案件ID
    tenant_id: str                     # 租户ID
    analyst_id: Optional[str]          # 分析师ID
    delegated_token: str               # MCP委托Token
    run_id: str                        # 本次运行ID
    
    # ==================== 输入处理 ====================
    user_raw_query: str                # 用户原始输入
    attachment_ids: List[str]          # 附件ID列表
    attachment_texts: List[Dict]       # 附件解析文本
    
    # ==================== 语言处理 ====================
    input_language: Literal["zh", "en", "th", "unknown"]
    output_language: Literal["zh", "en", "th"]
    detected_language_confidence: float
    
    # ==================== 意图识别 ====================
    intent_type: Literal[
        "query_case_brief",            # 查询案件摘要
        "trace_fund_path",             # 追踪资金路径
        "expand_graph",                # 扩展关系图谱
        "generate_case_analysis",      # 生成案件分析
        "generate_link_report",        # 生成链路报告
        "qa_knowledge_base",           # 知识库问答
        "general_chat",                # 通用对话
        "unknown"                      # 未知意图
    ]
    intent_confidence: float           # 意图置信度
    extracted_entities: Dict[str, Any] # 提取实体 {account_ids, dates, amounts, names}
    
    # ==================== 路由决策 ====================
    route_level: Literal["L1_rule", "L2_vector", "L3_llm"]  # 使用的路由层级
    target_domain_id: Optional[str]    # 目标领域ID
    domain_similarity_score: Optional[float]  # 领域匹配分数
    route_trace: List[str]             # 路由决策链路
    
    # ==================== SOP 执行 ====================
    sop_level: Literal["L1_dynamic", "L2_rag", "L3_react"]  # SOP来源层级
    active_sop_id: Optional[str]       # 当前SOP模板ID
    sop_name: Optional[str]            # SOP名称
    sop_steps: Optional[List[Dict]]    # SOP步骤列表
    sop_output_spec: Optional[Dict]    # SOP输出规范
    sop_fallback_trace: List[str]      # SOP降级痕迹
    
    # ==================== 记忆系统 ====================
    # 短期记忆（当前会话）
    messages: List[BaseMessage]        # LangGraph原生消息栈
    
    # 中期记忆（会话摘要）
    retrieved_mid_digest: Optional[str]  # 召回的会话摘要
    new_mid_digest: Optional[str]      # 新生成的摘要
    mid_digest_trigger_count: int      # 触发摘要的消息计数
    
    # 长期记忆（向量记忆库）
    retrieved_long_memory: Optional[List[Dict]]  # 召回的长期记忆
    new_long_memory_facts: Optional[List[Dict]]  # 新抽取的事实
    memory_dedup_count: int            # 去重后的记忆数
    memory_conflict_resolved: List[Dict]  # 解决的记忆冲突
    
    # ==================== MCP 工具调用 ====================
    mcp_plan: Optional[Dict]           # MCP调用计划
    mcp_parallel_groups: List[List[str]]  # 并行调用分组
    
    # MCP原始返回（来自Go业务层）
    case_brief: Optional[Dict]         # 案件摘要
    graph_raw: Optional[Dict]          # 原始图谱数据
    trace_fund_raw: Optional[Dict]     # 原始资金链路
    radix_search_hits: Optional[List[Dict]]  # 情报检索结果
    neighborhood_expansion: Optional[Dict]   # 邻域扩展结果
    
    # MCP调用审计
    tool_calls_log: List[Dict]         # 工具调用日志
    mcp_tool_errors: List[Dict]        # 工具调用错误
    mcp_retry_count: int               # 重试次数
    
    # ==================== RAG 知识库 ====================
    kb_enabled: bool                   # RAG是否启用
    kb_query_expanded: Optional[str]   # 扩展后的检索query
    kb_retrieved_chunks: Optional[List[Dict]]  # 检索到的知识片段
    kb_relevance_scores: Optional[List[float]]  # 相关性分数
    
    # ==================== 图谱解读 ====================
    # ⚠️ 注意：Agent不持久化原始业务图，只做解读
    graph_interpreted: Optional[Dict]  # 解读后的图谱
    graph_risk_nodes: Optional[List[Dict]]  # 风险节点
    graph_key_paths: Optional[List[Dict]]   # 关键路径
    graph_render_spec: Optional[Dict]  # 前端渲染规约
    
    # ==================== 推理与分析 ====================
    reasoning_plan: Optional[Dict]     # 推理计划
    fund_path_analysis: Optional[str]  # 资金路径分析
    risk_assessment: Optional[Dict]    # 风险评估
    pattern_matches: Optional[List[Dict]]  # 匹配的风险模式
    case_analysis: Optional[str]       # 案件综合分析
    link_report_markdown: Optional[str]  # 链路报告Markdown
    
    # ==================== 安全防护 ====================
    evidence_citations: List[str]      # 证据引用列表
    evidence_missing: List[str]        # 缺失的证据引用
    hallucination_check_passed: bool   # 幻觉检测通过
    safety_issues: List[Dict]          # 安全问题列表
    
    # ==================== 报告导出 ====================
    report_meta: Optional[Dict]        # 报告元数据
    report_export_format: Optional[Literal["markdown", "pdf"]]
    report_attachment_id: Optional[str]  # 导出后的附件ID
    
    # ==================== 最终输出 ====================
    final_stream_reply: str            # SSE流式输出文本
    final_output_language: str         # 最终输出语言
    
    # ==================== 执行控制 ====================
    error_occurred: bool               # 是否发生错误
    error_message: Optional[str]       # 错误消息
    execution_time_ms: int             # 执行时间
    token_usage: Optional[Dict]        # Token使用情况
```

---

## 🎯 核心节点详细设计

### 1️⃣ Ingestion Node（输入摄取节点）
**职责**：接收用户输入，初始化 state

```python
def ingestion_node(state: AgentState) -> AgentState:
    """
    输入摄取节点
    - 接收HTTP请求参数
    - 初始化state字段
    - 记录会话元数据
    """
    return {
        **state,
        "session_id": generate_session_id(),
        "run_id": generate_run_id(),
        "execution_time_ms": 0,
        "error_occurred": False,
        "messages": [],
        "tool_calls_log": [],
        "mcp_tool_errors": [],
        "route_trace": [],
        "sop_fallback_trace": []
    }
```

---

### 2️⃣ Language Detection Node（语言检测节点）
**职责**：识别输入语言，设置输出语言

```python
def language_detection_node(state: AgentState) -> AgentState:
    """
    语言检测节点
    - 规则优先：关键词快速识别（泰语字符/中文/英文）
    - LLM增强：复杂混合语言场景
    - 输出置信度
    """
    query = state["user_raw_query"]
    
    # 规则检测
    if contains_thai_chars(query):
        return {**state, "input_language": "th", "detected_language_confidence": 0.95}
    elif contains_chinese_chars(query):
        return {**state, "input_language": "zh", "detected_language_confidence": 0.95}
    elif is_mostly_english(query):
        return {**state, "input_language": "en", "detected_language_confidence": 0.90}
    
    # LLM增强检测
    llm_result = llm_detect_language(query)
    return {
        **state,
        "input_language": llm_result["language"],
        "detected_language_confidence": llm_result["confidence"]
    }
```

---

### 3️⃣ Intent Recognition Node（意图识别节点）
**职责**：精准识别用户意图

**三级识别策略**：

```python
def intent_recognition_node(state: AgentState) -> AgentState:
    """
    意图识别节点 - 三级策略
    
    L1: 规则优先（高速、高精度）
    - 关键词匹配：["追踪资金", "生成报告", "分析案件"]
    - 正则模式：资金链路查询、案件编号查询
    
    L2: 向量语义匹配
    - 预定义意图模板向量库
    - 余弦相似度匹配
    
    L3: LLM结构化输出
    - 复杂意图、混合意图
    - 带实体提取
    """
    query = state["user_raw_query"]
    
    # L1: 规则匹配
    rule_result = rule_based_intent_match(query)
    if rule_result["confidence"] > 0.85:
        return {
            **state,
            "intent_type": rule_result["intent"],
            "intent_confidence": rule_result["confidence"],
            "extracted_entities": rule_result["entities"]
        }
    
    # L2: 向量匹配
    vector_result = semantic_intent_match(query, intent_template_db)
    if vector_result["confidence"] > 0.75:
        return {
            **state,
            "intent_type": vector_result["intent"],
            "intent_confidence": vector_result["confidence"],
            "extracted_entities": extract_entities_by_pattern(query)
        }
    
    # L3: LLM深度识别
    llm_result = llm_intent_recognition(query)
    return {
        **state,
        "intent_type": llm_result["intent"],
        "intent_confidence": llm_result["confidence"],
        "extracted_entities": llm_result["entities"]
    }
```

---

### 4️⃣ Entity Extraction Node（实体提取节点）
**职责**：提取关键实体（账户ID、金额、日期、人名等）

```python
def entity_extraction_node(state: AgentState) -> AgentState:
    """
    实体提取节点
    - 正则提取：账户号、金额、日期
    - NER模型：人名、地名、机构名
    - 上下文验证：实体合法性校验
    """
    query = state["user_raw_query"]
    existing_entities = state["extracted_entities"]
    
    # 正则提取
    regex_entities = {
        "account_ids": extract_account_ids(query),
        "amounts": extract_amounts(query),
        "dates": extract_dates(query)
    }
    
    # NER增强
    ner_entities = ner_extract(query, model="multilingual_ner")
    
    # 合并去重
    merged = merge_entities(existing_entities, regex_entities, ner_entities)
    
    return {**state, "extracted_entities": merged}
```

---

### 5️⃣ Attachment Parser Node（附件解析节点）
**职责**：解析附件，拉取OCR文本

```python
async def attachment_parser_node(state: AgentState) -> AgentState:
    """
    附件解析节点
    - MCP调用：向Go拉取attachment元数据
    - OCR文本提取（Go侧已完成）
    - 多附件并行处理
    """
    attachment_ids = state["attachment_ids"]
    
    if not attachment_ids:
        return state
    
    # 并行拉取
    tasks = [
        mcp_client.call("get_attachment_text", {"attachment_id": aid})
        for aid in attachment_ids
    ]
    results = await asyncio.gather(*tasks, return_exceptions=True)
    
    attachment_texts = []
    for aid, result in zip(attachment_ids, results):
        if isinstance(result, Exception):
            state["mcp_tool_errors"].append({
                "tool": "get_attachment_text",
                "attachment_id": aid,
                "error": str(result)
            })
        else:
            attachment_texts.append({
                "attachment_id": aid,
                "text": result["text"],
                "metadata": result["metadata"]
            })
    
    return {**state, "attachment_texts": attachment_texts}
```

---

### 6️⃣ Memory Recall Node（记忆召回节点）
**职责**：召回相关记忆（中期摘要 + 长期向量记忆）

```python
async def memory_recall_node(state: AgentState) -> AgentState:
    """
    记忆召回节点 - Mem0风格
    
    召回层级：
    1. 短期：state.messages（LangGraph原生）
    2. 中期：最近一次会话摘要
    3. 长期：向量检索案件级/分析师级记忆
    """
    case_id = state["case_id"]
    analyst_id = state["analyst_id"]
    query = state["user_raw_query"]
    
    # 中期记忆：读取最近的会话摘要
    mid_digest = await db.fetch_one("""
        SELECT memory_fact FROM mem0_memory
        WHERE scope_type = 'session' 
          AND scope_id = $1
          AND memory_type = 'mid_digest'
        ORDER BY updated_at DESC LIMIT 1
    """, state["thread_id"])
    
    # 长期记忆：向量检索
    query_embedding = await embed_query(query)
    long_memory = await db.fetch_all("""
        SELECT memory_id, memory_fact, importance_score, 
               1 - (embedding <=> $1) as similarity
        FROM mem0_memory
        WHERE scope_type IN ('case', 'analyst')
          AND scope_id IN ($2, $3)
          AND memory_type = 'long_fact'
          AND decay_factor > 0.3
        ORDER BY embedding <=> $1
        LIMIT 10
    """, query_embedding, case_id, analyst_id)
    
    return {
        **state,
        "retrieved_mid_digest": mid_digest["memory_fact"] if mid_digest else None,
        "retrieved_long_memory": [dict(row) for row in long_memory]
    }
```

---

### 7️⃣ Router Layer（路由层 - 三级路由）

#### L1: Rule-Based Router（规则路由）
```python
def rule_based_router(state: AgentState) -> AgentState:
    """
    L1规则路由 - 高速精准
    - 直接匹配：intent_type → domain_id
    - 案件类型映射：case_typology → domain_id
    """
    intent = state["intent_type"]
    
    # 直接映射规则
    INTENT_TO_DOMAIN = {
        "trace_fund_path": "fund_tracing",
        "generate_case_analysis": "case_analysis",
        "qa_knowledge_base": "knowledge_qa"
    }
    
    if intent in INTENT_TO_DOMAIN:
        return {
            **state,
            "route_level": "L1_rule",
            "target_domain_id": INTENT_TO_DOMAIN[intent],
            "domain_similarity_score": 1.0,
            "route_trace": ["L1_rule_matched"]
        }
    
    # 未命中，标记进入L2
    return {**state, "route_level": "L1_rule", "route_trace": ["L1_no_match"]}
```

#### L2: Semantic Vector Router（语义向量路由）
```python
async def semantic_vector_router(state: AgentState) -> AgentState:
    """
    L2语义向量路由
    - 查询向量化
    - 匹配cookbook_domains.description embedding
    - 返回最高相似度domain
    """
    query = state["user_raw_query"]
    query_embedding = await embed_query(query)
    
    # 向量检索
    domains = await db.fetch_all("""
        SELECT domain_id, display_name,
               1 - (embedding <=> $1) as similarity
        FROM cookbook_domains
        WHERE is_active = true
        ORDER BY embedding <=> $1
        LIMIT 3
    """, query_embedding)
    
    if domains and domains[0]["similarity"] > 0.70:  # 阈值
        return {
            **state,
            "route_level": "L2_vector",
            "target_domain_id": domains[0]["domain_id"],
            "domain_similarity_score": domains[0]["similarity"],
            "route_trace": state["route_trace"] + ["L2_vector_matched"]
        }
    
    # 未命中，标记进入L3
    return {
        **state,
        "route_level": "L2_vector",
        "route_trace": state["route_trace"] + ["L2_no_match"]
    }
```

#### L3: LLM Deep Router（LLM深度路由）
```python
async def llm_deep_router(state: AgentState) -> AgentState:
    """
    L3 LLM深度路由
    - 复杂意图、模糊查询
    - 读取全部domain描述
    - LLM推理最佳匹配
    """
    query = state["user_raw_query"]
    context = state["retrieved_mid_digest"]
    
    # 读取所有活跃domain
    domains = await db.fetch_all("""
        SELECT domain_id, display_name, description
        FROM cookbook_domains WHERE is_active = true
    """)
    
    prompt = f"""
    用户查询：{query}
    
    上下文记忆：{context}
    
    可用领域：
    {format_domains(domains)}
    
    请推理最匹配的领域ID，输出JSON：
    {{"domain_id": "...", "confidence": 0.0-1.0, "reasoning": "..."}}
    """
    
    llm_result = await llm_call(prompt, response_format="json")
    
    return {
        **state,
        "route_level": "L3_llm",
        "target_domain_id": llm_result["domain_id"],
        "domain_similarity_score": llm_result["confidence"],
        "route_trace": state["route_trace"] + [f"L3_llm_matched: {llm_result['reasoning']}"]
    }
```

---

### 8️⃣ SOP Loading Layer（SOP加载层 - 三级降级）

#### L1: Load Dynamic SOP
```python
async def load_dynamic_sop(state: AgentState) -> AgentState:
    """
    L1: 加载动态SOP模板
    - 查询sop_templates表
    - 过滤domain_id + case_typology
    - 取最高version、is_active=true
    """
    domain_id = state["target_domain_id"]
    case_typology = state.get("case_typology", "general")
    
    sop = await db.fetch_one("""
        SELECT sop_id, sop_name, sop_steps, sop_output_spec
        FROM sop_templates
        WHERE domain_id = $1
          AND case_typology = $2
          AND is_active = true
        ORDER BY version DESC
        LIMIT 1
    """, domain_id, case_typology)
    
    if sop:
        return {
            **state,
            "sop_level": "L1_dynamic",
            "active_sop_id": sop["sop_id"],
            "sop_name": sop["sop_name"],
            "sop_steps": sop["sop_steps"],
            "sop_output_spec": sop["sop_output_spec"],
            "sop_fallback_trace": ["L1_dynamic_sop_loaded"]
        }
    
    # 未命中，标记进入L2
    return {
        **state,
        "sop_level": "L1_dynamic",
        "sop_fallback_trace": ["L1_no_sop_found"]
    }
```

#### L2: RAG Retrieve SOP
```python
async def rag_retrieve_sop(state: AgentState) -> AgentState:
    """
    L2: RAG检索静态SOP范本
    - 在domain范围内检索kb_documents
    - doc_type = 'sop_blueprint'
    - LLM合成临时steps
    - Schema校验
    """
    domain_id = state["target_domain_id"]
    query = state["user_raw_query"]
    query_embedding = await embed_query(query)
    
    # RAG检索
    chunks = await db.fetch_all("""
        SELECT kd.title, kc.text, kc.position
        FROM kb_chunks kc
        JOIN kb_documents kd ON kc.doc_id = kd.doc_id
        WHERE kd.domain_id = $1
          AND kd.doc_type = 'sop_blueprint'
          AND kd.status = 'active'
        ORDER BY kc.embedding <=> $2
        LIMIT 5
    """, domain_id, query_embedding)
    
    if not chunks:
        return {
            **state,
            "sop_level": "L2_rag",
            "sop_fallback_trace": state["sop_fallback_trace"] + ["L2_no_rag_results"]
        }
    
    # LLM合成SOP
    context = "\n".join([c["text"] for c in chunks])
    synthesized_sop = await llm_synthesize_sop(
        query=query,
        context=context,
        allowed_skills=GLOBAL_ALLOWED_SKILLS
    )
    
    # Schema校验
    validation_result = validate_sop_schema(synthesized_sop)
    
    if validation_result["valid"]:
        return {
            **state,
            "sop_level": "L2_rag",
            "active_sop_id": "rag_synthesized",
            "sop_steps": synthesized_sop["steps"],
            "sop_output_spec": synthesized_sop["output_spec"],
            "sop_fallback_trace": state["sop_fallback_trace"] + ["L2_rag_synthesized"]
        }
    
    # 校验失败，进入L3
    return {
        **state,
        "sop_level": "L2_rag",
        "sop_fallback_trace": state["sop_fallback_trace"] + ["L2_schema_validation_failed"]
    }
```

#### L3: Global ReAct Fallback
```python
def global_react_fallback(state: AgentState) -> AgentState:
    """
    L3: 全局ReAct兜底
    - 使用全局允许的skill集合
    - LLM自由规划
    - 无预定义SOP结构
    """
    return {
        **state,
        "sop_level": "L3_react",
        "active_sop_id": "global_react",
        "sop_steps": None,  # 无固定steps
        "sop_output_spec": {"must_evidence_cite": True},
        "sop_fallback_trace": state["sop_fallback_trace"] + ["L3_global_react_fallback"]
    }
```

---

### 9️⃣ MCP Orchestrator（MCP编排节点）

```python
async def mcp_orchestrator_node(state: AgentState) -> AgentState:
    """
    MCP工具编排节点
    - 根据sop_steps规划调用
    - 识别可并行的skill
    - 容错处理
    """
    sop_steps = state["sop_steps"]
    delegated_token = state["delegated_token"]
    
    if not sop_steps:
        # L3 ReAct模式，LLM动态规划
        return await react_mcp_execution(state)
    
    # 分析依赖，构建并行组
    parallel_groups = analyze_dependencies(sop_steps)
    
    results = {}
    errors = []
    
    for group in parallel_groups:
        # 并行执行一组
        tasks = [
            mcp_client.call(
                skill_name=step["skill"],
                params=step["params"],
                headers={"Authorization": f"Bearer {delegated_token}"}
            )
            for step in group
        ]
        
        group_results = await asyncio.gather(*tasks, return_exceptions=True)
        
        for step, result in zip(group, group_results):
            if isinstance(result, Exception):
                errors.append({
                    "skill": step["skill"],
                    "error": str(result),
                    "step_desc": step["desc"]
                })
            else:
                results[step["skill"]] = result
    
    # 合并到state
    return {
        **state,
        "case_brief": results.get("get_case_brief"),
        "graph_raw": results.get("expand_neighborhood"),
        "trace_fund_raw": results.get("trace_funds"),
        "radix_search_hits": results.get("radix_search"),
        "mcp_tool_errors": state["mcp_tool_errors"] + errors,
        "tool_calls_log": generate_tool_log(parallel_groups, results, errors)
    }
```

---

### 🔟 Graph Interpretation Node（图谱解读节点）

```python
def graph_interpretation_node(state: AgentState) -> AgentState:
    """
    图谱解读节点
    - 消费Go返回的graph_raw
    - 风险节点识别
    - 关键路径提取
    - 生成前端渲染规约
    - ⚠️ 不持久化原始业务图
    """
    graph_raw = state["graph_raw"]
    
    if not graph_raw:
        return state
    
    # 风险模式匹配
    risk_nodes = identify_risk_nodes(
        nodes=graph_raw["nodes"],
        edges=graph_raw["edges"],
        patterns=RISK_PATTERNS
    )
    
    # 关键路径提取
    key_paths = extract_key_paths(
        graph=graph_raw,
        risk_nodes=risk_nodes,
        max_depth=4
    )
    
    # 前端渲染规约
    render_spec = {
        "layout": "force_directed",
        "node_size_by": "transaction_amount",
        "color_by": "risk_score",
        "highlight_paths": [p["path_id"] for p in key_paths]
    }
    
    return {
        **state,
        "graph_interpreted": {
            "summary": f"识别到{len(risk_nodes)}个风险节点，{len(key_paths)}条关键路径",
            "risk_nodes": risk_nodes,
            "key_paths": key_paths
        },
        "graph_risk_nodes": risk_nodes,
        "graph_key_paths": key_paths,
        "graph_render_spec": render_spec
    }
```

---

### 1️⃣1️⃣ Reasoning Executor（推理执行节点）

```python
async def reasoning_executor_node(state: AgentState) -> AgentState:
    """
    推理执行节点
    - 综合分析：案件摘要 + 图谱 + 资金链路 + RAG知识
    - 风险评分
    - 模式匹配
    - 生成分析报告
    """
    # 构建推理上下文
    context = build_reasoning_context(
        case_brief=state["case_brief"],
        graph_interpreted=state["graph_interpreted"],
        fund_trace=state["trace_fund_raw"],
        kb_chunks=state["kb_retrieved_chunks"],
        radix_hits=state["radix_search_hits"]
    )
    
    # 并行推理任务
    tasks = [
        analyze_fund_path(context),
        calculate_risk_score(context),
        match_risk_patterns(context)
    ]
    
    fund_analysis, risk_score, patterns = await asyncio.gather(*tasks)
    
    # 生成综合报告
    case_analysis = await llm_generate_analysis(
        context=context,
        fund_analysis=fund_analysis,
        risk_score=risk_score,
        patterns=patterns,
        output_language=state["output_language"],
        evidence_ids=extract_evidence_ids(state)  # 强制引用
    )
    
    return {
        **state,
        "fund_path_analysis": fund_analysis,
        "risk_assessment": risk_score,
        "pattern_matches": patterns,
        "case_analysis": case_analysis
    }
```

---

### 1️⃣2️⃣ Safety Guard Node（安全防护节点）

```python
def safety_guard_node(state: AgentState) -> AgentState:
    """
    安全防护节点
    - 证据引用校验
    - 幻觉检测
    - 敏感信息过滤
    """
    case_analysis = state["case_analysis"]
    case_brief = state["case_brief"]
    
    # 提取分析中的证据引用
    cited_evidence_ids = extract_evidence_citations(case_analysis)
    
    # 验证引用合法性
    valid_evidence_ids = set(case_brief.get("evidence_ids", []))
    missing_citations = []
    
    for eid in cited_evidence_ids:
        if eid not in valid_evidence_ids:
            missing_citations.append(eid)
    
    # 幻觉检测
    hallucination_check = detect_hallucination(
        generated_text=case_analysis,
        source_data={
            "case_brief": case_brief,
            "graph": state["graph_interpreted"],
            "fund_trace": state["trace_fund_raw"]
        }
    )
    
    safety_issues = []
    if missing_citations:
        safety_issues.append({
            "type": "invalid_evidence_citation",
            "details": missing_citations
        })
    
    if not hallucination_check["passed"]:
        safety_issues.append({
            "type": "potential_hallucination",
            "details": hallucination_check["suspicious_claims"]
        })
    
    return {
        **state,
        "evidence_citations": list(cited_evidence_ids),
        "evidence_missing": missing_citations,
        "hallucination_check_passed": hallucination_check["passed"],
        "safety_issues": safety_issues
    }
```

---

### 1️⃣3️⃣ Memory Digest Node（记忆摘要节点）

```python
async def memory_digest_node(state: AgentState) -> AgentState:
    """
    记忆摘要节点 - Mem0核心
    
    1. 中期记忆：会话消息滚动摘要
    2. 长期记忆：抽取业务事实
    3. 去重与冲突解决
    4. 记忆衰减
    """
    messages = state["messages"]
    case_id = state["case_id"]
    analyst_id = state["analyst_id"]
    
    # ===== 中期记忆：滚动摘要 =====
    new_mid_digest = None
    if len(messages) > MID_DIGEST_THRESHOLD:
        new_mid_digest = await llm_summarize_conversation(
            messages=messages[-20:],  # 最近20条
            previous_digest=state["retrieved_mid_digest"]
        )
    
    # ===== 长期记忆：事实抽取 =====
    new_facts = await llm_extract_long_facts(
        case_analysis=state["case_analysis"],
        fund_analysis=state["fund_path_analysis"],
        risk_assessment=state["risk_assessment"]
    )
    
    # 向量化
    fact_embeddings = await embed_texts([f["fact"] for f in new_facts])
    
    # ===== 去重 =====
    existing_memories = await db.fetch_all("""
        SELECT memory_id, memory_fact, embedding
        FROM mem0_memory
        WHERE scope_type = 'case' AND scope_id = $1
    """, case_id)
    
    deduplicated_facts = dedup_memories(
        new_facts=new_facts,
        new_embeddings=fact_embeddings,
        existing_memories=existing_memories,
        similarity_threshold=0.92
    )
    
    # ===== 冲突解决 =====
    conflict_resolved = resolve_memory_conflicts(
        new_facts=deduplicated_facts,
        existing_memories=existing_memories
    )
    
    return {
        **state,
        "new_mid_digest": new_mid_digest,
        "new_long_memory_facts": deduplicated_facts,
        "memory_dedup_count": len(new_facts) - len(deduplicated_facts),
        "memory_conflict_resolved": conflict_resolved
    }
```

---

### 1️⃣4️⃣ Persist All Node（持久化节点）

```python
async def persist_all_node(state: AgentState) -> AgentState:
    """
    全量持久化节点
    - checkpoints (LangGraph)
    - conversations
    - tool_calls
    - mem0_memory
    - sessions元数据
    """
    async with db.transaction():
        # 1. 保存会话
        await db.execute("""
            INSERT INTO sessions (
                session_id, case_id, thread_id, run_id, 
                analyst_id, tenant_id, status, execution_time_ms
            ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
        """, state["session_id"], state["case_id"], state["thread_id"],
            state["run_id"], state["analyst_id"], state["tenant_id"],
            "completed", state["execution_time_ms"])
        
        # 2. 保存对话
        for msg in state["messages"]:
            await db.execute("""
                INSERT INTO conversations (conv_id, thread_id, role, content)
                VALUES ($1, $2, $3, $4)
            """, generate_id(), state["thread_id"], msg.type, msg.content)
        
        # 3. 保存工具调用日志
        for tool_call in state["tool_calls_log"]:
            await db.execute("""
                INSERT INTO tool_calls (
                    call_id, session_id, case_id, tool_name,
                    input_params, output_result, success
                ) VALUES ($1, $2, $3, $4, $5, $6, $7)
            """, generate_id(), state["session_id"], state["case_id"],
                tool_call["tool"], tool_call["params"],
                tool_call["result"], tool_call["success"])
        
        # 4. 保存中期记忆
        if state["new_mid_digest"]:
            embedding = await embed_text(state["new_mid_digest"])
            await db.execute("""
                INSERT INTO mem0_memory (
                    memory_id, scope_type, scope_id, memory_fact,
                    memory_type, embedding, importance_score
                ) VALUES ($1, $2, $3, $4, $5, $6, $7)
            """, generate_id(), "session", state["thread_id"],
                state["new_mid_digest"], "mid_digest", embedding, 0.7)
        
        # 5. 保存长期记忆
        for fact in state["new_long_memory_facts"]:
            await db.execute("""
                INSERT INTO mem0_memory (
                    memory_id, scope_type, scope_id, memory_fact,
                    memory_type, embedding, importance_score, decay_factor
                ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
            """, generate_id(), fact["scope_type"], fact["scope_id"],
                fact["fact"], "long_fact", fact["embedding"],
                fact["importance"], 1.0)
    
    return state
```

---

## 🔄 条件边与流程控制

```python
# 路由层条件边
def route_level_decision(state: AgentState) -> str:
    """决定使用哪一级路由"""
    if state.get("target_domain_id"):
        return "sop_loading"
    
    route_level = state.get("route_level")
    if route_level == "L1_rule":
        return "L2_vector_router"
    elif route_level == "L2_vector":
        return "L3_llm_router"
    else:
        return "sop_loading"

# SOP层条件边
def sop_level_decision(state: AgentState) -> str:
    """决定使用哪一级SOP"""
    if state.get("sop_steps"):
        return "mcp_orchestrator"
    
    sop_level = state.get("sop_level")
    if sop_level == "L1_dynamic":
        return "L2_rag_sop"
    elif sop_level == "L2_rag":
        return "L3_react_sop"
    else:
        return "mcp_orchestrator"

# RAG条件边
def should_use_rag(state: AgentState) -> str:
    """判断是否使用RAG"""
    return "kb_retrieve" if state.get("kb_enabled", True) else "graph_interpret"

# 报告导出条件边
def should_export_report(state: AgentState) -> str:
    """判断是否导出报告"""
    intent = state["intent_type"]
    return "export_report" if intent in ["generate_link_report", "generate_case_analysis"] else "persist_all"
```

---

## 🏗️ StateGraph 组装

```python
from langgraph.graph import StateGraph, END

def build_agent_graph() -> StateGraph:
    """构建完整的 LangGraph"""
    
    workflow = StateGraph(AgentState)
    
    # ===== 添加所有节点 =====
    workflow.add_node("ingestion", ingestion_node)
    workflow.add_node("language_detection", language_detection_node)
    workflow.add_node("intent_recognition", intent_recognition_node)
    workflow.add_node("entity_extraction", entity_extraction_node)
    workflow.add_node("attachment_parser", attachment_parser_node)
    workflow.add_node("memory_recall", memory_recall_node)
    
    # 路由层
    workflow.add_node("L1_rule_router", rule_based_router)
    workflow.add_node("L2_vector_router", semantic_vector_router)
    workflow.add_node("L3_llm_router", llm_deep_router)
    
    # SOP层
    workflow.add_node("L1_dynamic_sop", load_dynamic_sop)
    workflow.add_node("L2_rag_sop", rag_retrieve_sop)
    workflow.add_node("L3_react_sop", global_react_fallback)
    
    # 执行层
    workflow.add_node("mcp_orchestrator", mcp_orchestrator_node)
    workflow.add_node("kb_retrieve", kb_retrieve_node)
    workflow.add_node("graph_interpret", graph_interpretation_node)
    workflow.add_node("reasoning", reasoning_executor_node)
    workflow.add_node("safety_guard", safety_guard_node)
    workflow.add_node("memory_digest", memory_digest_node)
    workflow.add_node("export_report", export_report_node)
    workflow.add_node("persist_all", persist_all_node)
    
    # ===== 添加边 =====
    # 预处理链
    workflow.set_entry_point("ingestion")
    workflow.add_edge("ingestion", "language_detection")
    workflow.add_edge("language_detection", "intent_recognition")
    workflow.add_edge("intent_recognition", "entity_extraction")
    workflow.add_edge("entity_extraction", "attachment_parser")
    workflow.add_edge("attachment_parser", "memory_recall")
    
    # 路由层条件边
    workflow.add_edge("memory_recall", "L1_rule_router")
    workflow.add_conditional_edges(
        "L1_rule_router",
        route_level_decision,
        {
            "sop_loading": "L1_dynamic_sop",
            "L2_vector_router": "L2_vector_router"
        }
    )
    workflow.add_conditional_edges(
        "L2_vector_router",
        route_level_decision,
        {
            "sop_loading": "L1_dynamic_sop",
            "L3_llm_router": "L3_llm_router"
        }
    )
    workflow.add_edge("L3_llm_router", "L1_dynamic_sop")
    
    # SOP层条件边
    workflow.add_conditional_edges(
        "L1_dynamic_sop",
        sop_level_decision,
        {
            "mcp_orchestrator": "mcp_orchestrator",
            "L2_rag_sop": "L2_rag_sop"
        }
    )
    workflow.add_conditional_edges(
        "L2_rag_sop",
        sop_level_decision,
        {
            "mcp_orchestrator": "mcp_orchestrator",
            "L3_react_sop": "L3_react_sop"
        }
    )
    workflow.add_edge("L3_react_sop", "mcp_orchestrator")
    
    # 执行层
    workflow.add_conditional_edges(
        "mcp_orchestrator",
        should_use_rag,
        {
            "kb_retrieve": "kb_retrieve",
            "graph_interpret": "graph_interpret"
        }
    )
    workflow.add_edge("kb_retrieve", "graph_interpret")
    workflow.add_edge("graph_interpret", "reasoning")
    workflow.add_edge("reasoning", "safety_guard")
    workflow.add_edge("safety_guard", "memory_digest")
    
    # 持久化层
    workflow.add_conditional_edges(
        "memory_digest",
        should_export_report,
        {
            "export_report": "export_report",
            "persist_all": "persist_all"
        }
    )
    workflow.add_edge("export_report", "persist_all")
    workflow.add_edge("persist_all", END)
    
    return workflow.compile(
        checkpointer=PostgresCheckpointer(db_conn),
        interrupt_before=[],  # 无需人工介入点
        interrupt_after=[]
    )
```

---

## 🚀 FastAPI 集成

```python
from fastapi import FastAPI, HTTPException
from fastapi.responses import StreamingResponse
from langchain_core.messages import HumanMessage

app = FastAPI()
agent_graph = build_agent_graph()

@app.post("/chatbot")
async def chatbot_endpoint(request: ChatRequest):
    """
    SSE流式对话接口
    """
    # 初始化state
    initial_state: AgentState = {
        "user_raw_query": request.query,
        "thread_id": request.thread_id or request.case_id,
        "case_id": request.case_id,
        "tenant_id": request.tenant_id,
        "delegated_token": request.token,
        "analyst_id": request.analyst_id,
        "attachment_ids": request.attachment_ids or [],
        "output_language": request.output_language or "zh",
        "kb_enabled": request.enable_kb,
        "messages": [HumanMessage(content=request.query)]
    }
    
    async def event_stream():
        """SSE事件流"""
        try:
            # 执行Graph
            async for event in agent_graph.astream(
                initial_state,
                config={"configurable": {"thread_id": initial_state["thread_id"]}}
            ):
                # 流式输出节点进度
                if isinstance(event, dict):
                    node_name = list(event.keys())[0]
                    yield f"data: {json.dumps({'type': 'node', 'node': node_name})}\n\n"
                    
                    # 如果是reasoning节点，流式输出分析文本
                    if node_name == "reasoning":
                        state = event[node_name]
                        if "case_analysis" in state:
                            yield f"data: {json.dumps({'type': 'text', 'content': state['case_analysis']})}\n\n"
            
            # 最终结果
            final_state = await agent_graph.aget_state(
                config={"configurable": {"thread_id": initial_state["thread_id"]}}
            )
            
            yield f"data: {json.dumps({'type': 'complete', 'state': final_state})}\n\n"
            
        except Exception as e:
            yield f"data: {json.dumps({'type': 'error', 'message': str(e)})}\n\n"
    
    return StreamingResponse(
        event_stream(),
        media_type="text/event-stream"
    )
```

---

## 📦 MCP Skill 定义

```yaml
# apispec.yaml 示例
skills:
  - name: get_case_brief
    description: 获取案件摘要与证据列表
    parameters:
      type: object
      properties:
        case_id:
          type: string
          description: 案件ID（可选，token中已包含）
      required: []
    
  - name: expand_neighborhood
    description: 扩展账户关系图谱
    parameters:
      type: object
      properties:
        account_ids:
          type: array
          items:
            type: string
          description: 起始账户ID列表
        depth:
          type: integer
          description: 扩展深度（1-4）
          default: 2
      required: ["account_ids"]
  
  - name: trace_funds
    description: 追踪资金流转链路
    parameters:
      type: object
      properties:
        source_account:
          type: string
        target_account:
          type: string
        time_range:
          type: object
          properties:
            start: {type: string, format: date-time}
            end: {type: string, format: date-time}
      required: ["source_account"]
  
  - name: radix_search
    description: 外部情报检索
    parameters:
      type: object
      properties:
        entity_name:
          type: string
        entity_type:
          type: string
          enum: ["person", "company", "account"]
      required: ["entity_name", "entity_type"]
  
  - name: propose_finding
    description: 提交调查结论（需四眼复核）
    parameters:
      type: object
      properties:
        finding_text:
          type: string
        evidence_ids:
          type: array
          items:
            type: string
        confidence_level:
          type: string
          enum: ["high", "medium", "low"]
      required: ["finding_text", "evidence_ids"]
```

---

## 🎨 Prompt 工程关键点

### 1. 意图识别 Prompt
```python
INTENT_RECOGNITION_PROMPT = """
你是221b反洗钱分析助手。根据用户输入识别意图。

用户输入：{query}

上下文记忆：{context}

请输出JSON：
{{
  "intent": "query_case_brief | trace_fund_path | expand_graph | generate_case_analysis | generate_link_report | qa_knowledge_base | general_chat | unknown",
  "confidence": 0.0-1.0,
  "entities": {{
    "account_ids": [],
    "amounts": [],
    "dates": [],
    "names": []
  }},
  "reasoning": "..."
}}
"""
```

### 2. SOP合成 Prompt
```python
SOP_SYNTHESIS_PROMPT = """
你是SOP生成专家。根据检索到的知识片段，生成结构化SOP。

用户查询：{query}

检索到的知识：
{rag_chunks}

允许的skill列表（只能使用这些）：
{allowed_skills}

请输出JSON格式SOP：
{{
  "steps": [
    {{"skill": "get_case_brief", "desc": "获取案件摘要", "params": {{}}}},
    {{"skill": "trace_funds", "desc": "追踪资金", "params": {{"depth": 3}}}}
  ],
  "output_spec": {{
    "must_evidence_cite": true,
    "supported_language": ["zh", "en", "th"]
  }}
}}

⚠️ 严格约束：
1. skill名称必须在允许列表中
2. params必须符合skill的schema
3. steps之间有依赖关系时标注depends_on
"""
```

### 3. 案件分析 Prompt
```python
CASE_ANALYSIS_PROMPT = """
你是资深反洗钱分析师。基于以下信息生成案件分析报告。

案件摘要：
{case_brief}

图谱解读：
{graph_interpreted}

资金链路：
{fund_trace}

外部情报：
{radix_hits}

知识库参考：
{kb_chunks}

⚠️ 必须遵守的规则：
1. 每处结论必须引用证据ID，格式：[证据ID: xxx]
2. 不得编造不存在的证据
3. 输出语言：{output_language}
4. 包含风险评分（0-100）
5. 列出关键风险点

请输出完整分析报告（Markdown格式）。
"""
```

---

## 🔧 核心工具函数

### 依赖分析（并行调用）
```python
def analyze_dependencies(sop_steps: List[Dict]) -> List[List[Dict]]:
    """
    分析SOP步骤依赖，构建并行执行组
    
    返回：[[无依赖的steps], [依赖第一组的steps], ...]
    """
    graph = nx.DiGraph()
    
    for i, step in enumerate(sop_steps):
        graph.add_node(i, step=step)
        if "depends_on" in step:
            for dep in step["depends_on"]:
                dep_idx = next(j for j, s in enumerate(sop_steps) if s["skill"] == dep)
                graph.add_edge(dep_idx, i)
    
    # 拓扑排序分层
    layers = list(nx.topological_generations(graph))
    
    return [[sop_steps[i] for i in layer] for layer in layers]
```

### 记忆去重
```python
def dedup_memories(
    new_facts: List[Dict],
    new_embeddings: List[np.ndarray],
    existing_memories: List[Dict],
    similarity_threshold: float = 0.92
) -> List[Dict]:
    """
    基于向量相似度去重记忆
    """
    unique_facts = []
    
    for fact, embedding in zip(new_facts, new_embeddings):
        is_duplicate = False
        
        for existing in existing_memories:
            similarity = cosine_similarity(embedding, existing["embedding"])
            if similarity > similarity_threshold:
                is_duplicate = True
                break
        
        if not is_duplicate:
            unique_facts.append({**fact, "embedding": embedding})
    
    return unique_facts
```

---

## 📊 性能优化策略

### 1. 并行执行
- **预处理层**：语言检测 + 意图识别可并行
- **MCP调用**：无依赖的skill并行调用
- **推理层**：资金分析 + 风险评分 + 模式匹配并行

### 2. 缓存策略
```python
# domain描述向量缓存
@lru_cache(maxsize=100)
async def get_domain_embeddings():
    return await db.fetch_all("SELECT domain_id, embedding FROM cookbook_domains")

# SOP模板缓存
@lru_cache(maxsize=200)
async def get_sop_template(domain_id: str, case_typology: str):
    return await db.fetch_one(...)
```

### 3. 早期退出
- 规则路由命中后，跳过向量路由
- SOP L1命中后，跳过L2/L3
- 意图明确时，跳过实体提取

---

## 🛡️ 错误处理与容错

```python
class AgentError(Exception):
    """Agent基础异常"""
    pass

class MCPToolError(AgentError):
    """MCP工具调用失败"""
    def __init__(self, tool_name: str, error: str):
        self.tool_name = tool_name
        self.error = error

class SOPLoadError(AgentError):
    """SOP加载失败"""
    pass

# 容错装饰器
def fault_tolerant_node(fallback_value=None):
    def decorator(func):
        async def wrapper(state: AgentState) -> AgentState:
            try:
                return await func(state)
            except Exception as e:
                logging.error(f"Node {func.__name__} failed: {e}")
                state["error_occurred"] = True
                state["error_message"] = str(e)
                if fallback_value is not None:
                    return {**state, **fallback_value}
                return state
        return wrapper
    return decorator
```

---

## 📈 可观测性

### 日志结构
```python
import structlog

logger = structlog.get_logger()

# 节点执行日志
logger.info(
    "node_executed",
    node="intent_recognition",
    thread_id=state["thread_id"],
    intent=state["intent_type"],
    confidence=state["intent_confidence"],
    duration_ms=elapsed
)

# MCP调用日志
logger.info(
    "mcp_call",
    tool=skill_name,
    case_id=state["case_id"],
    params=params,
    success=True,
    duration_ms=elapsed
)

# SOP降级日志
logger.warning(
    "sop_fallback",
    from_level="L1_dynamic",
    to_level="L2_rag",
    domain_id=state["target_domain_id"],
    reason="no_matching_sop"
)
```

### Metrics
```python
from prometheus_client import Counter, Histogram

# 意图识别准确率
intent_accuracy = Counter("agent_intent_accuracy", ["intent_type", "correct"])

# 路由层级分布
route_level_distribution = Counter("agent_route_level", ["level"])

# SOP降级率
sop_fallback_rate = Counter("agent_sop_fallback", ["from_level", "to_level"])

# 节点执行时间
node_duration = Histogram("agent_node_duration_seconds", ["node_name"])
```

---

## 🎯 后续优化方向

### Phase 2 优化
1. **动态路由权重学习**：根据历史准确率调整L1/L2/L3权重
2. **记忆重要性自动打分**：基于访问频率、时效性、案件结果
3. **SOP自动演化**：根据分析师反馈优化SOP模板
4. **多模态输入**：图片、视频附件解析

### Phase 3 优化
1. **联邦学习**：跨租户知识共享（隐私保护）
2. **强化学习**：优化工具调用顺序
3. **主动学习**：不确定时请求人工标注
4. **可解释性增强**：生成推理链路可视化

---

## 📝 总结

这套 LangGraph 架构的核心优势：

✅ **高精度路由**：三级路由策略，规则+向量+LLM逐级兜底  
✅ **强容错性**：SOP三级降级，MCP调用失败不崩溃  
✅ **记忆增强**：Mem0三层记忆，去重+冲突解决+衰减  
✅ **多语言原生**：从输入到输出全链路多语言  
✅ **安全可靠**：证据引用强制校验，幻觉检测  
✅ **高度可扩展**：新增domain只需挂载bundle，无需改代码  
✅ **性能优化**：并行执行+缓存+早期退出  

---

**下一步**：我们可以讨论：
1. 具体某个节点的实现细节
2. Prompt工程的优化
3. 性能瓶颈点的解决方案
4. 与现有221b-go系统的集成方案
5. 测试策略与评估指标
