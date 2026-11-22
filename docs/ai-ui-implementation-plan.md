# 221B反欺诈平台 AI-UI 实施计划

## 📋 项目概述

在现有221b-web Vue3前端基础上，植入17个AI能力入口点，实现"AI辅助+人工决策"的反洗钱调查工作流。

### 核心设计原则

1. **非侵入式增强**：AI功能作为增强层，不破坏现有UI结构
2. **图谱双轨制**：
   - **基础图谱**（现有）：显示数据库真实节点/边关系
   - **AI增强图谱**：在基础图谱上叠加AI分析结果（风险标注、分组、路径高亮）
   - 用户可通过开关切换AI增强层显示/隐藏
3. **人机协作**：所有AI结果需人工确认，标注"AI生成"水印
4. **渐进式实现**：按优先级分3个阶段实施（P0/P1/P2）
5. **Mock优先**：后端未就绪前，UI完整可交互，Mock数据模拟AI响应

---

## 🎯 实施范围

### 阶段划分

| 阶段 | 功能 | 复杂度 | 工作量 | 依赖 |
|------|------|--------|--------|------|
| **P0 快速原型** | 核心5个AI入口 | 低 | 2天 | 仅前端Mock |
| **P1 完整植入** | 全部17个入口 | 中 | 3天 | 仅前端Mock |
| **P2 后端对接** | 接入真实AI-Agent API | 高 | 5天 | 221b-ai-agent就绪 |

### P0 核心功能（优先实现）

1. ✅ 案件详情-图tab：**AI图谱智能解读**（重点）
2. ⚡ 案件列表：**AI快速预览**
3. 📄 案件详情-摘要tab：**AI生成研判报告**
4. ⚠️ 案件详情-摘要tab：**AI风险重评估**
5. 🤖 案件详情-右侧：**AI-Copilot对话面板**（已规划）

### P1 完整植入（全17个入口）

6. 🕵️ 图tab：AI框选节点深度研判
7. 🔍 证据tab：AI证据智能分析
8. 📈 资金tab：AI资金链路分析
9. 📝 时间线tab：AI智能补全归类
10. ✍️ 复核tab：AI生成调查发现草稿
11. 🧐 复核tab：AI审计完整性校验
12. 🤖 案件详情头部：AI执行受托协查
13. 🤖 案件列表：AI批量风险初筛
14. 🧠 告警详情：AI告警研判&建议立案
15. 📚 报告预览：AI知识库补充
16. ✨ 报告预览：多语言润色
17. 📝 报告预览：证据引用校验

---

## 🏗️ 技术架构设计

### 1. 图谱双轨制实现方案

#### 当前实现分析

```javascript
// TabGraph.vue 现有逻辑
const layout = computed(() => {
  const nodes = session.graph?.nodes || []  // 来自 Neo4j/PG
  const edges = session.graph?.edges || []
  // ... 布局计算
})
```

#### AI增强层设计

```
基础图层（Base Layer）          AI增强层（AI Enhancement Layer）
    ↓                                    ↓
┌─────────────────┐              ┌─────────────────┐
│ Neo4j/PG 原始图  │              │ 风险节点标注    │
│ • 节点/边        │    +         │ • 高危/可疑标记 │
│ • 基础属性      │  叠加        │ • 风险评分      │
│ • 固定样式      │              │ • AI推理依据    │
└─────────────────┘              └─────────────────┘
                                 ┌─────────────────┐
                                 │ 智能分组圈选    │
                                 │ • 洗钱集团      │
                                 │ • 钱骡账户      │
                                 └─────────────────┘
                                 ┌─────────────────┐
                                 │ 关键路径高亮    │
                                 │ • 资金流向      │
                                 │ • 动画效果      │
                                 └─────────────────┘
```

**实现方式**：

```vue
<template>
  <section>
    <!-- 工具栏 -->
    <div class="graph-toolbar">
      <button @click="toggleAILayer" :class="{active: showAILayer}">
        🕵️ AI智能解读 {{ showAILayer ? '(已启用)' : '' }}
      </button>
      <button @click="analyzeSelection" :disabled="!selectedNodes.length">
        🎯 分析选中节点 ({{ selectedNodes.length }})
      </button>
    </div>

    <!-- SVG 图谱 -->
    <svg :viewBox="`0 0 ${W} ${H}`" class="graph-svg">
      <!-- 基础图层：始终显示 -->
      <g class="base-layer">
        <g v-for="e in layout.edges" :key="e.id">
          <line ... />
        </g>
        <g v-for="n in layout.nodes" :key="n.id">
          <circle ... />
        </g>
      </g>

      <!-- AI增强层：可切换 -->
      <g v-if="showAILayer" class="ai-enhancement-layer">
        <!-- AI分组圈选 -->
        <g v-for="group in aiAnalysis.groups" :key="group.id">
          <ellipse :cx="group.cx" :cy="group.cy" 
                   :rx="group.rx" :ry="group.ry"
                   :fill="group.color" 
                   fill-opacity="0.15"
                   :stroke="group.color" 
                   stroke-width="2" 
                   stroke-dasharray="5,3" />
          <text :x="group.cx" :y="group.cy - group.ry - 10">
            {{ group.label }}
          </text>
        </g>

        <!-- AI风险标注 -->
        <g v-for="n in aiRiskyNodes" :key="n.id">
          <!-- 风险光晕 -->
          <circle :cx="n.p.x" :cy="n.p.y" :r="25"
                  :fill="n.riskColor" 
                  fill-opacity="0.2" />
          <!-- AI标记图标 -->
          <text :x="n.p.x + 12" :y="n.p.y - 12" 
                class="ai-badge">🤖</text>
          <!-- 风险分数 -->
          <text :x="n.p.x" :y="n.p.y + 50" 
                class="risk-score">{{ n.riskScore }}</text>
        </g>

        <!-- 关键路径高亮 -->
        <g v-for="path in aiKeyPaths" :key="path.id">
          <line v-for="edge in path.edges" :key="edge.id"
                :x1="edge.x1" :y1="edge.y1"
                :x2="edge.x2" :y2="edge.y2"
                stroke="#ff4444" 
                stroke-width="3"
                class="animated-path" />
        </g>
      </g>
    </svg>

    <!-- AI解读侧边面板 -->
    <AIGraphAnalysisPanel 
      v-if="showAIPanel"
      :analysis="aiAnalysis"
      @close="showAIPanel = false" />
  </section>
</template>
```

### 2. 组件架构

```
221b-web/src/
├── components/
│   ├── ai/                          # 新增：AI组件模块
│   │   ├── AICopilotPanel.vue       # AI对话面板（右侧全局）
│   │   ├── AIGraphAnalysisPanel.vue # 图谱AI解读侧边面板
│   │   ├── AIEvidencePanel.vue      # 证据AI分析面板
│   │   ├── AIReportModal.vue        # AI报告预览弹窗
│   │   ├── AIQuickPreview.vue       # 快速预览弹窗
│   │   ├── AIAuditChecklist.vue     # 审计检查清单
│   │   ├── AISOPModal.vue           # SOP执行弹窗
│   │   └── AILoadingIndicator.vue   # AI加载状态组件
│   └── shared/
│       ├── AIBadge.vue              # "AI生成"水印徽章
│       └── StreamingText.vue        # 流式文本显示
├── composables/
│   ├── useAIGraph.js                # 图谱AI增强逻辑
│   ├── useAICopilot.js              # AI对话逻辑
│   └── useAIMock.js                 # Mock数据生成器
├── services/
│   └── aiApi.js                     # AI-Agent API封装
├── TabGraph.vue                     # 修改：集成AI增强层
├── TabSummary.vue                   # 修改：添加AI按钮
├── TabEvidence.vue                  # 修改：添加AI按钮
├── TabTimeline.vue                  # 修改：添加AI按钮
├── CaseDetail.vue                   # 修改：右侧集成Copilot面板
└── CaseList.vue                     # 修改：添加AI预览按钮
```

### 3. 数据流设计

```
                    前端 UI
                       ↓
                  aiApi.js
                       ↓
        ┌──────────────┴──────────────┐
        ↓ (P0/P1: Mock)    (P2: 真实)  ↓
   useAIMock.js          221b-ai-agent (:7000)
        ↓                      ↓
   模拟延迟响应           LangGraph + MCP
   Mock复杂数据            ↓
        ↓              221b-go MCP (:8100)
        ↓                      ↓
        └──────────────┬───────┘
                       ↓
                  前端渲染结果
```

---

## 📐 详细UI设计

### 1. 图谱AI增强（TabGraph.vue - 核心重点）

#### 1.1 工具栏布局

```
┌────────────────────────────────────────────────────┐
│ 图 · 子图                         [结果被截断]     │
│ 数据源：Neo4j 优先，PG graph 表兜底                │
├────────────────────────────────────────────────────┤
│ [🕵️ AI智能解读] [🎯 分析选中节点(0)] [⚙️ 设置]   │
│ [✅ 显示风险标注] [✅ 显示分组] [✅ 显示关键路径]  │
└────────────────────────────────────────────────────┘
```

#### 1.2 AI分析结果示例（Mock数据）

```json
{
  "analysis_id": "ai-graph-20241122-001",
  "timestamp": "2024-11-22T16:45:00Z",
  "summary": "识别到3个可疑模式，7个高风险节点，2条关键资金链路",
  
  "risk_nodes": [
    {
      "node_id": "acc-HK-8899",
      "risk_score": 92,
      "risk_level": "high",
      "risk_reasons": [
        "24小时内大额分散转账（归集模式）",
        "与已知黑名单账户有2跳关系",
        "交易时间集中在凌晨2-4点"
      ],
      "ai_confidence": 0.89
    }
  ],
  
  "groups": [
    {
      "group_id": "mule-cluster-1",
      "label": "疑似钱骡账户集群",
      "node_ids": ["acc-001", "acc-002", "acc-003"],
      "pattern": "layering_mules",
      "color": "#ff6b6b",
      "center": {"x": 280, "y": 190},
      "radius": {"rx": 80, "ry": 60}
    },
    {
      "group_id": "pep-network",
      "label": "PEP关联网络",
      "node_ids": ["subj-HK-001", "acc-HK-9900"],
      "pattern": "pep_association",
      "color": "#ffd93d",
      "center": {"x": 420, "y": 190},
      "radius": {"rx": 60, "ry": 50}
    }
  ],
  
  "key_paths": [
    {
      "path_id": "path-001",
      "label": "主要洗钱链路",
      "edges": ["edge-1", "edge-2", "edge-3"],
      "total_amount": "2,450,000 HKD",
      "hops": 3,
      "risk_reason": "快速流转，最终进入离岸账户"
    }
  ],
  
  "patterns": [
    {
      "pattern_type": "layering",
      "confidence": 0.87,
      "description": "分层洗钱：资金通过多个中间账户快速流转，混淆来源"
    },
    {
      "pattern_type": "structuring",
      "confidence": 0.76,
      "description": "化整为零：大额拆分为多笔小额交易，规避监控阈值"
    }
  ]
}
```

#### 1.3 侧边面板设计

```vue
<!-- AIGraphAnalysisPanel.vue -->
<template>
  <aside class="ai-panel slide-in">
    <div class="panel-header">
      <h3>🕵️ AI图谱智能解读</h3>
      <button @click="$emit('close')" class="close-btn">×</button>
    </div>
    
    <div class="panel-body">
      <!-- AI生成标识 -->
      <AIBadge />
      
      <!-- 摘要 -->
      <section class="summary-box">
        <p>{{ analysis.summary }}</p>
        <span class="timestamp">分析时间: {{ formatTime(analysis.timestamp) }}</span>
      </section>

      <!-- 风险模式 -->
      <section>
        <h4>🎯 识别的风险模式</h4>
        <div v-for="p in analysis.patterns" :key="p.pattern_type" 
             class="pattern-card">
          <div class="pattern-header">
            <span class="pattern-name">{{ patternLabel(p.pattern_type) }}</span>
            <span class="confidence">可信度: {{ (p.confidence * 100).toFixed(0) }}%</span>
          </div>
          <p>{{ p.description }}</p>
        </div>
      </section>

      <!-- 高风险节点 -->
      <section>
        <h4>⚠️ 高风险节点 ({{ highRiskNodes.length }})</h4>
        <div v-for="n in highRiskNodes" :key="n.node_id" 
             class="risk-node-card"
             @click="highlightNode(n.node_id)">
          <div class="node-header">
            <span class="node-id">{{ n.node_id }}</span>
            <span class="risk-badge" :class="riskClass(n.risk_level)">
              {{ n.risk_score }}
            </span>
          </div>
          <ul class="risk-reasons">
            <li v-for="(r, i) in n.risk_reasons" :key="i">{{ r }}</li>
          </ul>
          <div class="ai-confidence">
            AI置信度: {{ (n.ai_confidence * 100).toFixed(0) }}%
          </div>
        </div>
      </section>

      <!-- 关键路径 -->
      <section>
        <h4>🔗 关键资金链路</h4>
        <div v-for="path in analysis.key_paths" :key="path.path_id"
             class="path-card"
             @click="highlightPath(path.path_id)">
          <div class="path-header">
            <span>{{ path.label }}</span>
            <span class="amount">{{ path.total_amount }}</span>
          </div>
          <p>{{ path.hops }}跳 · {{ path.risk_reason }}</p>
        </div>
      </section>

      <!-- 操作按钮 -->
      <div class="panel-actions">
        <button @click="exportAnalysis" class="btn-secondary">
          导出分析结果
        </button>
        <button @click="applyToReport" class="btn-primary">
          应用到报告
        </button>
      </div>
    </div>
  </aside>
</template>

<style scoped>
.ai-panel {
  position: fixed;
  right: 0;
  top: 60px;
  width: 360px;
  height: calc(100vh - 60px);
  background: white;
  border-left: 2px solid #1a4d8f;
  box-shadow: -4px 0 12px rgba(0,0,0,0.1);
  overflow-y: auto;
  z-index: 100;
}

.slide-in {
  animation: slideIn 0.3s ease-out;
}

@keyframes slideIn {
  from { transform: translateX(100%); }
  to { transform: translateX(0); }
}

.risk-node-card:hover {
  background: #f0f8ff;
  cursor: pointer;
  transform: translateX(-4px);
  transition: all 0.2s;
}

.animated-path {
  stroke-dasharray: 10;
  animation: dash 2s linear infinite;
}

@keyframes dash {
  to { stroke-dashoffset: -20; }
}
</style>
```

### 2. AI快速预览（CaseList.vue）

#### 2.1 列表行按钮

```vue
<!-- 修改 CaseList.vue -->
<template>
  <tbody>
    <tr v-for="c in cases" :key="c.case_id">
      <td>{{ c.case_id }}</td>
      <td>
        <span class="state-badge" :class="badgeClass(c.state)">
          {{ stateLabel(c.state) }}
        </span>
      </td>
      <td>{{ c.alert_source || '—' }}</td>
      
      <!-- 新增：AI预评分列 -->
      <td>
        <span v-if="c.ai_risk_score" class="ai-score">
          {{ c.ai_risk_score }}
          <span class="ai-mini-badge">AI</span>
        </span>
        <span v-else class="muted">—</span>
      </td>
      
      <td>
        <button @click="openCase(c.case_id)" class="btn-sm">查看</button>
        <!-- 新增：AI快速预览按钮 -->
        <button @click="showAIPreview(c.case_id)" 
                class="btn-sm btn-ai"
                title="AI快速预览">
          ⚡
        </button>
      </td>
    </tr>
  </tbody>
</template>

<script setup>
import { ref } from 'vue'
import AIQuickPreview from './components/ai/AIQuickPreview.vue'

const previewCaseId = ref(null)
const showPreview = ref(false)

function showAIPreview(caseId) {
  previewCaseId.value = caseId
  showPreview.value = true
}
</script>
```

#### 2.2 快速预览弹窗

```vue
<!-- components/ai/AIQuickPreview.vue -->
<template>
  <div v-if="show" class="modal-overlay" @click.self="$emit('close')">
    <div class="modal-content quick-preview">
      <div class="modal-header">
        <h3>⚡ AI快速预览 - {{ caseId }}</h3>
        <button @click="$emit('close')" class="close-btn">×</button>
      </div>
      
      <div class="modal-body">
        <AIBadge text="AI生成摘要，仅供参考" />
        
        <!-- 加载中 -->
        <AILoadingIndicator v-if="loading" message="AI分析中..." />
        
        <!-- 预览内容 -->
        <div v-else-if="preview" class="preview-content">
          <div class="risk-overview">
            <div class="risk-score-big" :class="riskClass(preview.risk_level)">
              {{ preview.risk_score }}
            </div>
            <div>
              <p class="risk-label">{{ riskLabel(preview.risk_level) }}</p>
              <p class="risk-reason">{{ preview.primary_risk }}</p>
            </div>
          </div>

          <section>
            <h4>📌 案件要点</h4>
            <ul>
              <li v-for="(point, i) in preview.key_points" :key="i">
                {{ point }}
              </li>
            </ul>
          </section>

          <section>
            <h4>🚩 风险指标</h4>
            <div class="risk-indicators">
              <div v-for="ind in preview.risk_indicators" 
                   :key="ind.name"
                   class="indicator">
                <span class="ind-label">{{ ind.name }}</span>
                <span class="ind-value" :class="indClass(ind.severity)">
                  {{ ind.value }}
                </span>
              </div>
            </div>
          </section>

          <section>
            <h4>💡 AI建议</h4>
            <p>{{ preview.recommendation }}</p>
          </section>

          <div class="preview-footer">
            <p class="muted small">
              AI分析基于：{{ preview.evidence_count }}条证据，
              {{ preview.transaction_count }}笔交易
            </p>
            <p class="muted small">
              生成时间：{{ formatTime(preview.generated_at) }}
            </p>
          </div>
        </div>

        <!-- 错误状态 -->
        <div v-else-if="error" class="error-box">
          <p>❌ AI分析失败：{{ error }}</p>
          <button @click="retry" class="btn-secondary">重试</button>
        </div>
      </div>

      <div class="modal-footer">
        <button @click="$emit('close')" class="btn-secondary">关闭</button>
        <button @click="openFullCase" class="btn-primary">
          打开完整案件
        </button>
      </div>
    </div>
  </div>
</template>

<script setup>
import { ref, watch } from 'vue'
import { generateAIQuickPreview } from '@/composables/useAIMock'

const props = defineProps({
  show: Boolean,
  caseId: String
})

const loading = ref(false)
const preview = ref(null)
const error = ref(null)

watch(() => props.show, async (show) => {
  if (show && props.caseId) {
    await loadPreview()
  }
})

async function loadPreview() {
  loading.value = true
  error.value = null
  try {
    // 模拟网络延迟
    await new Promise(resolve => setTimeout(resolve, 800))
    preview.value = await generateAIQuickPreview(props.caseId)
  } catch (e) {
    error.value = e.message
  } finally {
    loading.value = false
  }
}
</script>
```

### 3. AI Copilot对话面板（CaseDetail.vue右侧）

#### 3.1 布局调整

```vue
<!-- CaseDetail.vue -->
<template>
  <div class="case-detail-layout">
    <!-- 左侧主内容区 -->
    <main class="col detail">
      <!-- 原有内容 -->
      <TabSummary v-show="activeTab === 'summary'" />
      <!-- ... -->
    </main>

    <!-- 右侧AI Copilot面板 -->
    <AICopilotPanel 
      v-if="session.caseId"
      :case-id="session.caseId" 
      class="copilot-sidebar" />
  </div>
</template>

<style scoped>
.case-detail-layout {
  display: flex;
  height: 100%;
  gap: 0;
}

.col.detail {
  flex: 1;
  min-width: 0; /* 防止flex子元素溢出 */
}

.copilot-sidebar {
  width: 380px;
  flex-shrink: 0;
  border-left: 2px solid #ddd;
  background: #fafafa;
}
</style>
```

#### 3.2 Copilot组件

```vue
<!-- components/ai/AICopilotPanel.vue -->
<template>
  <aside class="copilot-panel">
    <div class="panel-header">
      <h3>🤖 AI调查助手</h3>
      <button @click="collapsed = !collapsed" class="collapse-btn">
        {{ collapsed ? '◀' : '▶' }}
      </button>
    </div>

    <div v-show="!collapsed" class="panel-body">
      <!-- 消息列表 -->
      <div class="messages-container" ref="messagesEl">
        <div v-for="msg in messages" :key="msg.id" 
             class="message"
             :class="msg.role">
          <div class="message-avatar">
            {{ msg.role === 'user' ? '👤' : '🤖' }}
          </div>
          <div class="message-content">
            <div v-if="msg.role === 'assistant' && msg.streaming" class="streaming">
              <StreamingText :text="msg.content" />
            </div>
            <div v-else v-html="renderMarkdown(msg.content)"></div>
            <span class="message-time">{{ formatTime(msg.timestamp) }}</span>
          </div>
        </div>

        <!-- AI思考中 -->
        <div v-if="thinking" class="message assistant thinking">
          <div class="message-avatar">🤖</div>
          <div class="message-content">
            <div class="typing-indicator">
              <span></span><span></span><span></span>
            </div>
          </div>
        </div>
      </div>

      <!-- 输入框 -->
      <div class="input-container">
        <textarea 
          v-model="userInput"
          @keydown.enter.exact.prevent="sendMessage"
          placeholder="向AI助手提问..."
          rows="3"
          :disabled="thinking"></textarea>
        <button @click="sendMessage" 
                :disabled="!userInput.trim() || thinking"
                class="send-btn">
          {{ thinking ? '思考中...' : '发送' }}
        </button>
      </div>

      <!-- 快捷提示 -->
      <div v-if="messages.length === 0" class="quick-prompts">
        <p class="muted small">试试问我：</p>
        <button v-for="prompt in quickPrompts" 
                :key="prompt"
                @click="userInput = prompt"
                class="prompt-chip">
          {{ prompt }}
        </button>
      </div>
    </div>
  </aside>
</template>

<script setup>
import { ref, nextTick, onMounted } from 'vue'
import { marked } from 'marked'
import StreamingText from '../shared/StreamingText.vue'
import { chatWithAI } from '@/composables/useAICopilot'

const props = defineProps({
  caseId: { type: String, required: true }
})

const messages = ref([])
const userInput = ref('')
const thinking = ref(false)
const collapsed = ref(false)
const messagesEl = ref(null)

const quickPrompts = [
  '这个案件的主要风险是什么？',
  '分析一下资金流向',
  '有哪些可疑的交易模式？',
  '需要补充哪些证据？'
]

async function sendMessage() {
  if (!userInput.value.trim() || thinking.value) return

  const userMsg = {
    id: Date.now(),
    role: 'user',
    content: userInput.value,
    timestamp: new Date().toISOString()
  }
  messages.value.push(userMsg)
  
  const question = userInput.value
  userInput.value = ''
  thinking.value = true

  await nextTick()
  scrollToBottom()

  try {
    // Mock流式响应
    const assistantMsg = {
      id: Date.now() + 1,
      role: 'assistant',
      content: '',
      streaming: true,
      timestamp: new Date().toISOString()
    }
    messages.value.push(assistantMsg)

    // 模拟流式输出
    const response = await chatWithAI(props.caseId, question, messages.value)
    
    // 逐字输出
    for (let i = 0; i < response.length; i++) {
      await new Promise(resolve => setTimeout(resolve, 20))
      assistantMsg.content += response[i]
      scrollToBottom()
    }
    
    assistantMsg.streaming = false
  } catch (error) {
    messages.value.push({
      id: Date.now() + 2,
      role: 'assistant',
      content: `抱歉，出现错误：${error.message}`,
      timestamp: new Date().toISOString()
    })
  } finally {
    thinking.value = false
  }
}

function scrollToBottom() {
  nextTick(() => {
    if (messagesEl.value) {
      messagesEl.value.scrollTop = messagesEl.value.scrollHeight
    }
  })
}

function renderMarkdown(text) {
  return marked(text)
}

onMounted(() => {
  // 欢迎消息
  messages.value.push({
    id: Date.now(),
    role: 'assistant',
    content: `你好！我是AI调查助手。我已经加载了案件 **${props.caseId}** 的上下文，有什么可以帮你的？`,
    timestamp: new Date().toISOString()
  })
})
</script>

<style scoped>
.copilot-panel {
  display: flex;
  flex-direction: column;
  height: 100%;
  background: white;
}

.panel-header {
  padding: 0.75rem 1rem;
  border-bottom: 1px solid #ddd;
  display: flex;
  justify-content: space-between;
  align-items: center;
  background: #1a4d8f;
  color: white;
}

.messages-container {
  flex: 1;
  overflow-y: auto;
  padding: 1rem;
  display: flex;
  flex-direction: column;
  gap: 1rem;
}

.message {
  display: flex;
  gap: 0.5rem;
  align-items: flex-start;
}

.message.user {
  flex-direction: row-reverse;
}

.message.user .message-content {
  background: #e3f2fd;
  border-radius: 12px 12px 0 12px;
}

.message.assistant .message-content {
  background: #f5f5f5;
  border-radius: 12px 12px 12px 0;
}

.message-content {
  padding: 0.75rem 1rem;
  max-width: 85%;
}

.input-container {
  padding: 1rem;
  border-top: 1px solid #ddd;
  display: flex;
  gap: 0.5rem;
}

.input-container textarea {
  flex: 1;
  resize: none;
  border: 1px solid #ccc;
  border-radius: 6px;
  padding: 0.5rem;
  font-family: inherit;
}

.send-btn {
  align-self: flex-end;
  padding: 0.5rem 1rem;
  background: #1a4d8f;
  color: white;
  border: none;
  border-radius: 6px;
  cursor: pointer;
}

.send-btn:disabled {
  background: #ccc;
  cursor: not-allowed;
}

.quick-prompts {
  padding: 0 1rem 1rem;
  display: flex;
  flex-wrap: wrap;
  gap: 0.5rem;
}

.prompt-chip {
  padding: 0.25rem 0.75rem;
  background: #e8f0fe;
  border: 1px solid #1a4d8f;
  border-radius: 16px;
  font-size: 0.85rem;
  cursor: pointer;
  transition: all 0.2s;
}

.prompt-chip:hover {
  background: #1a4d8f;
  color: white;
}

.typing-indicator {
  display: flex;
  gap: 4px;
  padding: 0.5rem 0;
}

.typing-indicator span {
  width: 8px;
  height: 8px;
  background: #999;
  border-radius: 50%;
  animation: typing 1.4s infinite;
}

.typing-indicator span:nth-child(2) {
  animation-delay: 0.2s;
}

.typing-indicator span:nth-child(3) {
  animation-delay: 0.4s;
}

@keyframes typing {
  0%, 60%, 100% { transform: translateY(0); }
  30% { transform: translateY(-10px); }
}
</style>
```

---

## 🔧 Mock数据生成器

### composables/useAIMock.js

```javascript
// Mock AI responses for P0/P1 development

export function generateAIQuickPreview(caseId) {
  return new Promise((resolve) => {
    setTimeout(() => {
      resolve({
        case_id: caseId,
        risk_score: Math.floor(Math.random() * 40) + 60, // 60-100
        risk_level: 'high',
        primary_risk: '疑似分层洗钱：资金通过5个中间账户快速流转，最终进入离岸账户',
        key_points: [
          '涉及7个关联账户，其中3个为新开户（开户<30天）',
          '24小时内完成8笔大额转账，总计2,450,000 HKD',
          '主体账户持有人为PEP（政治公众人物）',
          '交易时间异常：80%集中在凌晨2-5点'
        ],
        risk_indicators: [
          { name: '交易金额', value: '245万 HKD', severity: 'high' },
          { name: '交易频率', value: '8笔/24h', severity: 'medium' },
          { name: 'PEP风险', value: '是', severity: 'high' },
          { name: '跨境风险', value: '涉及3个司法辖区', severity: 'medium' }
        ],
        recommendation: '建议立即立案调查，优先追踪资金最终流向，调取离岸账户开户资料',
        evidence_count: 15,
        transaction_count: 23,
        generated_at: new Date().toISOString()
      })
    }, 800)
  })
}

export function generateAIGraphAnalysis(graphData) {
  const nodes = graphData?.nodes || []
  const edges = graphData?.edges || []

  // 随机选择一些节点作为高风险节点
  const riskyNodeIds = nodes
    .filter(() => Math.random() > 0.7)
    .map(n => n.id)
    .slice(0, Math.min(3, nodes.length))

  return {
    analysis_id: `ai-graph-${Date.now()}`,
    timestamp: new Date().toISOString(),
    summary: `识别到${Math.floor(Math.random() * 3) + 1}个可疑模式，${riskyNodeIds.length}个高风险节点，${Math.floor(Math.random() * 2) + 1}条关键资金链路`,
    
    risk_nodes: riskyNodeIds.map((nodeId, i) => ({
      node_id: nodeId,
      risk_score: 75 + Math.floor(Math.random() * 25),
      risk_level: i === 0 ? 'high' : 'medium',
      risk_reasons: [
        '24小时内大额分散转账（归集模式）',
        '与已知黑名单账户有2跳关系',
        '交易时间集中在非工作时段'
      ].slice(0, Math.floor(Math.random() * 2) + 2),
      ai_confidence: 0.7 + Math.random() * 0.25
    })),

    groups: [
      {
        group_id: 'mule-cluster-1',
        label: '疑似钱骡账户集群',
        node_ids: riskyNodeIds.slice(0, 2),
        pattern: 'layering_mules',
        color: '#ff6b6b',
        center: { x: 280, y: 190 },
        radius: { rx: 80, ry: 60 }
      }
    ],

    key_paths: edges.length > 2 ? [
      {
        path_id: 'path-001',
        label: '主要洗钱链路',
        edges: edges.slice(0, 3).map(e => e.id),
        total_amount: '2,450,000 HKD',
        hops: 3,
        risk_reason: '快速流转，最终进入离岸账户'
      }
    ] : [],

    patterns: [
      {
        pattern_type: 'layering',
        confidence: 0.87,
        description: '分层洗钱：资金通过多个中间账户快速流转，混淆来源'
      },
      {
        pattern_type: 'structuring',
        confidence: 0.76,
        description: '化整为零：大额拆分为多笔小额交易，规避监控阈值'
      }
    ]
  }
}

export async function chatWithAI(caseId, question, history) {
  // 模拟思考延迟
  await new Promise(resolve => setTimeout(resolve, 500))

  const responses = {
    '风险': `根据我对案件 ${caseId} 的分析，主要风险包括：

1. **分层洗钱风险（高）**：资金通过5层账户流转，典型的layering模式
2. **结构化交易风险（中）**：多笔交易金额刚好低于报告阈值
3. **PEP关联风险（高）**：主体账户持有人为政治公众人物

建议优先调查第一层和最后一层账户的实际控制人。`,
    
    '资金': `资金流向分析如下：

\`\`\`
源头账户 (acc-001) 
  → 2,450,000 HKD
    → 中间层1 (acc-002, acc-003) 拆分为5笔
      → 中间层2 (acc-HK-8899) 归集
        → 离岸账户 (acc-offshore-001)
\`\`\`

**关键发现**：
- 中间层账户均为新开户（<30天）
- 资金在24小时内完成全部流转
- 最终流入开曼群岛账户`,

    '证据': `当前证据清单：

✅ **已收集** (15条)
- 银行交易记录: 8笔
- 账户开户资料: 7份
  
⚠️ **待补充**
- 离岸账户受益所有人信息
- 中间账户持有人身份证明
- 交易对手方背景调查报告

建议通过MCP工具 \`radix_search\` 查询更多关联实体。`,

    default: `关于"${question}"，我需要调用以下工具来获取准确信息：

1. 查询案件摘要 (\`get_case_brief\`)
2. 扩展关系网络 (\`expand_neighborhood\`)
3. 追踪资金链路 (\`trace_funds\`)

由于当前为Mock模式，暂时无法执行真实查询。待AI-Agent后端接入后，我将能够：
- 实时查询案件数据
- 执行复杂的图谱分析
- 生成详细的调查报告

请在完整模式下重新提问，或尝试询问"风险"、"资金"、"证据"等关键词。`
  }

  // 简单关键词匹配
  for (const [keyword, response] of Object.entries(responses)) {
    if (keyword !== 'default' && question.includes(keyword)) {
      return response
    }
  }

  return responses.default
}

export function generateAIReport(caseId, reportType = 'full') {
  const reports = {
    full: `# 案件调查报告 - ${caseId}

## AI生成 | 需人工复核

---

## 一、案件概要

**案件编号**: ${caseId}  
**调查时间**: ${new Date().toLocaleDateString()}  
**AI分析置信度**: 87%

### 主要发现

本案涉及**疑似分层洗钱活动**，资金通过多层账户流转，最终进入离岸账户。涉案金额约 **2,450,000 HKD**，涉及 **7个关联账户**。

---

## 二、风险评估

| 风险类型 | 等级 | 评分 | 说明 |
|---------|------|------|------|
| 洗钱风险 | 高 | 92 | 典型分层洗钱模式 |
| PEP风险 | 高 | 88 | 主体为政治公众人物 |
| 跨境风险 | 中 | 75 | 涉及3个司法辖区 |

---

## 三、资金链路分析

\`\`\`mermaid
graph LR
    A[源头账户] -->|245万| B[中间层1]
    B -->|拆分5笔| C[中间层2]
    C -->|归集| D[离岸账户]
\`\`\`

### 关键链路

1. **acc-001** → **acc-002** (950,000 HKD)
2. **acc-002** → **acc-HK-8899** (5笔，共900,000 HKD)
3. **acc-HK-8899** → **acc-offshore-001** (2,450,000 HKD)

**时间跨度**: 24小时  
**跳数**: 3跳  
**异常特征**: 全部交易发生在凌晨2-5点

---

## 四、证据清单

### 已收集证据 (15条)

1. **EVID-001**: 银行交易记录 - acc-001 → acc-002
2. **EVID-002**: 账户开户申请表 - acc-HK-8899
3. ...

### 待补充证据

- [ ] 离岸账户受益所有人声明
- [ ] 中间账户持有人身份证明文件
- [ ] 交易对手方尽职调查报告

---

## 五、调查建议

1. **立即冻结**: 建议冻结 acc-HK-8899 及后续账户
2. **国际协作**: 向开曼群岛金融监管局发起司法协助请求
3. **深度调查**: 对中间层账户持有人进行约谈
4. **扩展调查**: 使用 \`expand_neighborhood\` 工具查找更多关联实体

---

## 六、合规声明

⚠️ **本报告由AI自动生成，仅供参考。**

- 所有结论需经人工分析师复核确认
- 证据引用已标注来源（EVID-xxx）
- AI置信度 <70% 的段落已高亮提示

**复核人**: _____________  
**复核时间**: _____________  
**审批状态**: 待审批

---

*生成时间: ${new Date().toISOString()}*  
*AI模型: LangGraph + GPT-4*  
*版本: v1.0*`,

    fund_trace: `# 资金链路追踪报告

## 追踪参数

- **起始账户**: acc-001
- **最大跳数**: 4
- **时间范围**: 2024-11-01 ~ 2024-11-22
- **最小金额**: 10,000 HKD

## 发现的路径 (3条)

### 路径1: 主要洗钱链路 ⚠️

acc-001 → acc-002 → acc-HK-8899 → acc-offshore-001

**总金额**: 2,450,000 HKD  
**时间跨度**: 18小时  
**风险等级**: 高

### 路径2: 次要分支

acc-001 → acc-003 → acc-HK-7788

**总金额**: 350,000 HKD

---

*AI生成 | 需人工复核*`
  }

  return reports[reportType] || reports.full
}
```

---

## 📅 实施时间表

### P0 阶段 (2天)

**Day 1 上午**
- [x] 创建组件目录结构
- [x] 实现 `useAIMock.js` Mock数据生成器
- [x] 实现 `AIBadge.vue` 和 `AILoadingIndicator.vue`

**Day 1 下午**
- [ ] 实现 `useAIGraph.js` 图谱增强逻辑
- [ ] 修改 `TabGraph.vue`，集成AI增强层（开关、叠加层）
- [ ] 实现 `AIGraphAnalysisPanel.vue` 侧边面板

**Day 2 上午**
- [ ] 修改 `CaseList.vue`，添加AI快速预览按钮
- [ ] 实现 `AIQuickPreview.vue` 弹窗组件

**Day 2 下午**
- [ ] 实现 `AICopilotPanel.vue` 对话面板
- [ ] 修改 `CaseDetail.vue` 布局，集成Copilot
- [ ] 集成测试，修复样式问题

### P1 阶段 (3天)

**Day 3**
- [ ] 修改 `TabSummary.vue`：添加"生成报告"、"风险重评估"按钮
- [ ] 实现 `AIReportModal.vue` 报告预览弹窗
- [ ] 修改 `TabEvidence.vue`：添加"证据智能分析"按钮
- [ ] 实现 `AIEvidencePanel.vue` 面板

**Day 4**
- [ ] 修改 `TabTimeline.vue`：添加"智能补全归类"按钮
- [ ] 修改 `TabTrace.vue`：添加"资金链路分析"按钮
- [ ] 实现复核tab相关组件（调查发现草稿、审计校验）
- [ ] 实现 `AISOPModal.vue` SOP执行弹窗

**Day 5**
- [ ] 实现告警详情页AI功能
- [ ] 实现案件列表批量操作
- [ ] 全功能集成测试
- [ ] 文档更新，录制Demo视频

### P2 阶段 (5天) - 后端对接

**Day 6-7**
- [ ] 创建 `services/aiApi.js`，封装AI-Agent API
- [ ] 替换Mock数据为真实API调用
- [ ] 实现SSE流式响应处理

**Day 8-9**
- [ ] 错误处理与降级策略
- [ ] 性能优化（防抖、缓存）
- [ ] 权限控制集成

**Day 10**
- [ ] 端到端测试
- [ ] 性能测试与监控埋点
- [ ] 上线准备

---

## 🎨 视觉设计规范

### AI元素标识

```css
/* AI生成徽章 */
.ai-badge {
  background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
  color: white;
  padding: 0.2rem 0.5rem;
  border-radius: 12px;
  font-size: 0.75rem;
  font-weight: 600;
}

/* AI风险色阶 */
.risk-high { background: #fee; color: #c00; }
.risk-medium { background: #fffbeb; color: #d97706; }
.risk-low { background: #f0fdf4; color: #16a34a; }

/* AI增强层可视化 */
.ai-enhancement-layer {
  opacity: 0.9;
  pointer-events: none; /* 不干扰基础图层交互 */
}

.ai-group-label {
  font-size: 11px;
  font-weight: 600;
  fill: #333;
  text-shadow: 0 0 3px white;
}

/* AI面板滑入动画 */
@keyframes slideInRight {
  from {
    transform: translateX(100%);
    opacity: 0;
  }
  to {
    transform: translateX(0);
    opacity: 1;
  }
}

.ai-panel-enter-active {
  animation: slideInRight 0.3s ease-out;
}
```

### 响应式设计

- 桌面端 (>1200px): 完整显示所有AI面板
- 平板端 (768-1200px): AI面板可折叠，覆盖式显示
- 移动端 (<768px): AI功能改为底部抽屉式

---

## ✅ 验收标准

### P0 验收

- [ ] 图谱AI增强层可正常开关，不影响基础图显示
- [ ] AI分析结果面板能正确显示Mock数据
- [ ] 快速预览弹窗加载流畅，数据完整
- [ ] Copilot对话支持多轮，流式输出正常
- [ ] 所有AI内容标注"AI生成"水印

### P1 验收

- [ ] 全部17个AI入口点可点击，有反馈
- [ ] 报告预览支持Markdown渲染
- [ ] 证据分析、时间线补全等功能逻辑正确
- [ ] 无功能JavaScript错误
- [ ] 移动端响应式正常

### P2 验收

- [ ] 真实AI API调用成功率 >95%
- [ ] 流式响应无卡顿
- [ ] 错误降级策略生效
- [ ] 性能指标达标（首次交互 <1s）

---

## 📊 监控指标

### 前端性能

- AI按钮点击响应时间 <200ms
- AI面板渲染时间 <500ms
- 图谱AI增强层渲染 <300ms

### 用户行为

- AI功能使用率（DAU/点击次数）
- AI建议采纳率（人工编辑后保留比例）
- 各AI功能使用频率排名

### 质量指标

- AI生成内容准确率（人工标注）
- 证据引用完整度
- 用户反馈满意度

---

## 🔗 相关文档

- 原始设计文档: `docs/ai-ui/design.md`
- AI-Agent能力清单: `docs/ai-agent-capabilities.md`
- LangGraph架构设计: `docs/langgraph-architecture-design-v2.md`
- 前端实现状态: `221b-web/IMPLEMENTATION_STATUS.md`

---

## 📝 附录：API接口定义（待后端实现）

```typescript
// POST /ai/graph/analyze
interface GraphAnalyzeRequest {
  case_id: string
  graph_data: {
    nodes: GraphNode[]
    edges: GraphEdge[]
  }
}

interface GraphAnalyzeResponse {
  analysis_id: string
  risk_nodes: RiskNode[]
  groups: GroupCluster[]
  key_paths: KeyPath[]
  patterns: Pattern[]
}

// POST /ai/chat
interface ChatRequest {
  case_id: string
  message: string
  history: Message[]
}

interface ChatResponse {
  message_id: string
  content: string  // 或者SSE流式返回
  tools_used?: string[]
}

// POST /ai/report/generate
interface ReportGenerateRequest {
  case_id: string
  report_type: 'full' | 'fund_trace' | 'summary'
  options?: {
    include_evidence_refs: boolean
    language: 'zh' | 'en' | 'th'
  }
}

interface ReportGenerateResponse {
  report_id: string
  content_markdown: string
  evidence_refs: string[]
  generated_at: string
}
```

---

**计划文档版本**: v1.0  
**创建时间**: 2024-11-22  
**维护人**: Claude (AI Architect)  
**状态**: 待开发
