# M3 技术规格：Session & Checkpoint 管理

**版本**: 1.0  
**日期**: 2024-12-11  
**状态**: 技术规格（无完整代码实现）

---

## 📋 执行摘要

**目标**: 为 LangGraph 图的状态持久化提供 PostgreSQL checkpointer，并通过 session 表管理多轮对话的 thread 生命周期。

**约束**:
- 不修改 `api/query.py` 的 `/query` 端点
- 不实现 M4 图的编排逻辑
- 密钥通过 `.env` 管理，不进仓库
- 使用现有 `config/settings.py` 的 Settings 类
- 对齐已有 `core/database.py` 的 async SQLAlchemy 模式
- 兼容 alembic `001_initial_schema.py` 已建立的 `checkpoints` / `sessions` / `conversations` 表

---

## 1. LangGraph Postgres Checkpointer 依赖与配置

### 1.1 依赖包（当前 langgraph>=0.2.0）

LangGraph 0.2.x 的 Postgres checkpointer 位于：
```python
from langgraph.checkpoint.postgres import PostgresSaver
```

**关键依赖**（已在 `requirements.txt` 中）:
- `langgraph>=0.2.0` — 核心图编排 + checkpoint 抽象
- `psycopg` (或 `psycopg2-binary>=2.9.9`) — PostgreSQL 同步驱动（PostgresSaver 内部使用）
- `asyncpg>=0.29.0` + `sqlalchemy[asyncio]>=2.0.23` — 用于 session_service 的异步查询

> **注意**: `PostgresSaver` 在 langgraph 0.2.x 中使用 **同步** `psycopg` 连接池。LangGraph 0.3+ 可能引入 async checkpointer，届时需重构。

### 1.2 连接字符串形态

```python
# PostgresSaver 需要同步连接字符串（psycopg DSN）
# 格式: postgresql://<user>:<password>@<host>:<port>/<dbname>
conn_string = settings.agent_db_url_sync  # 已在 settings.py:132 定义
# → "postgresql+psycopg2://b221:dev-password-change-me@localhost:5433/221b_agent"
```

**关键配置** (`config/settings.py` 已存在):
```python
@property
def agent_db_url_sync(self) -> str:
    return (
        f"postgresql+psycopg2://{self.agent_db_user}:{self.agent_db_password}"
        f"@{self.agent_db_host}:{self.agent_db_port}/{self.agent_db_name}"
    )
```

### 1.3 与已有 alembic checkpoints 表的兼容性

**现有表结构**（`alembic/versions/001_initial_schema.py:20-37`）:
```sql
CREATE TABLE checkpoints (
    thread_id TEXT NOT NULL,
    checkpoint_ns TEXT NOT NULL DEFAULT '',
    checkpoint_id TEXT NOT NULL,
    parent_checkpoint_id TEXT,
    checkpoint JSONB NOT NULL,
    metadata JSONB NOT NULL DEFAULT '{}',
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
    PRIMARY KEY (thread_id, checkpoint_ns, checkpoint_id)
);
```

**LangGraph PostgresSaver 期望的表结构**（0.2.x 默认）:
```sql
CREATE TABLE IF NOT EXISTS checkpoints (
    thread_id TEXT NOT NULL,
    checkpoint_ns TEXT NOT NULL DEFAULT '',
    checkpoint_id TEXT NOT NULL,
    parent_checkpoint_id TEXT,
    type TEXT,
    checkpoint JSONB NOT NULL,
    metadata JSONB NOT NULL DEFAULT '{}',
    PRIMARY KEY (thread_id, checkpoint_ns, checkpoint_id)
);
```

**差异点**:
1. ✅ **主键、JSONB 列、必填列完全一致** — 核心写入逻辑兼容
2. ⚠️ **缺失 `type` 列** — LangGraph 0.2.x 可能在写入时尝试设置该列（用于多 checkpointer 类型标记）
3. ⚠️ **多了 `created_at` 列** — alembic 001 添加的审计字段，不影响 LangGraph 读写

**兼容性策略（推荐）**:

**选项 A（向前兼容，推荐）**: 迁移表增加 `type` 列
- 在 `alembic/versions/002_add_checkpoint_type.py` 中：
  ```python
  op.add_column('checkpoints', sa.Column('type', sa.Text(), nullable=True))
  ```
- 保留 `created_at` 列（LangGraph 会忽略不认识的列）
- **优点**: 未来升级 LangGraph 0.3+ 时无缝衔接
- **缺点**: 需要执行一次迁移

**选项 B（当前兼容，快速启动）**: 保持现有表结构
- LangGraph 0.2.x 在缺少 `type` 列时会回退到只写核心字段（`checkpoint`, `metadata`）
- **优点**: 无需迁移，M3 立即可用
- **缺点**: 升级 LangGraph 0.3+ 时需补迁移

**本文档推荐选项 A**，在 M3 实施前先执行 002 迁移。

---

## 2. thread_id 契约与 sessions 表映射

### 2.1 Go 侧 thread_id 契约

**从 Go 侧代码** (`221b-go/internal/data/agent_client.go:35-56`):
```go
type runRequest struct {
    RunID          string `json:"run_id"`
    ThreadID       string `json:"thread_id"`  // ← Go 侧已使用 thread_id
    CaseID         string `json:"case_id"`
    Question       string `json:"question"`
    DelegatedToken string `json:"delegated_token"`
    // ...
}
```

**契约规范**（与 221b-go 对齐）:
- `thread_id == case_id` — 一个案件对应一个持久化图线程
- Go 侧在调用 Python Agent 时传递 `thread_id` 和 `case_id`，两者值相同
- Python Agent 在收到请求时：
  ```python
  thread_id = request.thread_id  # 或 case_id，两者等价
  config = {"configurable": {"thread_id": thread_id}}
  graph.invoke(state, config)
  ```

### 2.2 sessions 表结构

**现有表**（`alembic/versions/001_initial_schema.py:39-62`）:
```sql
CREATE TABLE sessions (
    session_id TEXT PRIMARY KEY,          -- UUID, 唯一会话标识
    user_id TEXT NOT NULL,                -- 用户 ID
    case_id TEXT NOT NULL,                -- 案件 ID
    thread_id TEXT NOT NULL,              -- LangGraph thread_id（== case_id）
    metadata JSONB NOT NULL DEFAULT '{}', -- 扩展字段（如 agent_type, graph_name）
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
    expires_at TIMESTAMP WITH TIME ZONE   -- 可选过期时间
);
CREATE INDEX idx_sessions_case ON sessions(case_id);
CREATE INDEX idx_sessions_user ON sessions(user_id);
CREATE INDEX idx_sessions_thread ON sessions(thread_id);
```

**字段映射逻辑**:
| 字段 | 来源 | 说明 |
|------|------|------|
| `session_id` | 自生成 UUID | 唯一标识一个会话实例（如同一案件的不同交互会话） |
| `user_id` | Go 请求 JWT claims | 当前操作用户 |
| `case_id` | Go 请求 `case_id` | 业务案件 ID |
| `thread_id` | 等于 `case_id` | LangGraph checkpoint 的线程 ID |
| `metadata` | 可选 | JSON 扩展（如 `{"graph_name": "QuickQueryGraph", "agent_type": "query"}`) |

**设计意图**:
- **一个 `case_id` 可能有多个 `session_id`**（如用户关闭页面后重新进入同一案件，创建新 session 但复用同一 thread_id/checkpoint）
- **`thread_id == case_id`** — 保证同一案件的所有会话共享同一个 LangGraph checkpoint 状态
- **`session_id` 用于前端标识单次交互会话**，`thread_id` 用于 LangGraph 状态持久化

---

## 3. core/checkpointer.py 对外 API

**文件职责**: 封装 `langgraph.checkpoint.postgres.PostgresSaver`，对 M4 图编排层暴露统一接口。

### 3.1 模块结构

```python
# core/checkpointer.py
"""LangGraph checkpointer factory and lifecycle management."""

from typing import Optional
from langgraph.checkpoint.postgres import PostgresSaver
from config.settings import get_settings

_checkpointer: Optional[PostgresSaver] = None


def get_checkpointer() -> PostgresSaver:
    """
    返回全局 PostgresSaver 实例（单例模式）。
    
    用于 M4 图编译：
        graph = StateGraph(...)
        # ... 添加节点
        compiled = graph.compile(checkpointer=get_checkpointer())
    
    Returns:
        PostgresSaver: 已初始化的 checkpointer
    
    Raises:
        RuntimeError: 如果数据库连接失败
    """
    global _checkpointer
    if _checkpointer is None:
        settings = get_settings()
        conn_string = settings.agent_db_url_sync
        
        # PostgresSaver 内部管理连接池（同步 psycopg pool）
        _checkpointer = PostgresSaver.from_conn_string(conn_string)
        
        # setup() 确保表存在（幂等操作，兼容已有表）
        _checkpointer.setup()
    
    return _checkpointer


async def dispose_checkpointer() -> None:
    """
    关闭 checkpointer 连接池（优雅关闭时调用）。
    
    注意：PostgresSaver 是同步对象，但我们提供 async 接口
    以便与其他 async dispose 方法统一（如 core/database.py:dispose_engine）。
    """
    global _checkpointer
    if _checkpointer is not None:
        # PostgresSaver 0.2.x 通过 __del__ 自动清理，无显式 close()
        # 如果后续版本提供 close() 方法，在此调用
        _checkpointer = None


def get_checkpoint_config(thread_id: str) -> dict:
    """
    构造 LangGraph invoke/stream 的 config 字典。
    
    Args:
        thread_id: 通常等于 case_id
    
    Returns:
        {"configurable": {"thread_id": thread_id}}
    
    用法示例：
        config = get_checkpoint_config(case_id)
        result = await graph.ainvoke(state, config)
    """
    return {"configurable": {"thread_id": thread_id}}
```

### 3.2 关键 API 总结

| 函数 | 返回类型 | 用途 |
|------|----------|------|
| `get_checkpointer()` | `PostgresSaver` | 单例获取 checkpointer，给 `graph.compile(checkpointer=...)` |
| `dispose_checkpointer()` | `None` | 优雅关闭连接池（app shutdown 时调用） |
| `get_checkpoint_config(thread_id)` | `dict` | 构造 `{"configurable": {"thread_id": "..."}}` |

### 3.3 PostgresSaver.setup() 行为

```python
# 内部逻辑（伪代码）
def setup(self):
    with self.pool.connection() as conn:
        conn.execute("""
            CREATE TABLE IF NOT EXISTS checkpoints (
                thread_id TEXT NOT NULL,
                checkpoint_ns TEXT NOT NULL DEFAULT '',
                checkpoint_id TEXT NOT NULL,
                parent_checkpoint_id TEXT,
                type TEXT,  -- ← 如果表中缺少此列，INSERT 时会忽略或报错
                checkpoint JSONB NOT NULL,
                metadata JSONB NOT NULL DEFAULT '{}',
                PRIMARY KEY (thread_id, checkpoint_ns, checkpoint_id)
            )
        """)
```

**兼容性说明**:
- 如果表已存在（alembic 001 创建），`CREATE TABLE IF NOT EXISTS` 不会重建表
- **写入时**: LangGraph 尝试写入 `type` 列，如果列不存在：
  - PostgreSQL 会抛出 `column "type" does not exist` 错误（如果使用 INSERT 显式列名）
  - 或 LangGraph 内部捕获并回退（取决于版本实现）
- **推荐**：在 M3 前执行 `alembic revision -m "add checkpoint type column"` 添加 `type TEXT` 列

---

## 4. services/session_service.py 方法签名

**文件职责**: 管理 `sessions` 表的 CRUD 操作，对齐 `core/database.py` 的 async SQLAlchemy 模式。

### 4.1 依赖与导入

```python
# services/session_service.py
"""Session lifecycle management for LangGraph threads."""

from datetime import datetime, timedelta
from typing import Optional
from uuid import uuid4

from sqlalchemy import select, update, delete
from sqlalchemy.ext.asyncio import AsyncSession

from core.database import get_db_session
from models.session import Session  # 见 4.4 节
```

### 4.2 核心方法签名

```python
class SessionService:
    """
    管理 sessions 表的异步操作。
    
    使用方式：
        async with get_db_session() as db:
            service = SessionService(db)
            session = await service.create_session(user_id="u123", case_id="c456")
    """
    
    def __init__(self, db: AsyncSession):
        self.db = db
    
    async def create_session(
        self,
        *,
        user_id: str,
        case_id: str,
        metadata: Optional[dict] = None,
        expires_in_seconds: Optional[int] = None,
    ) -> Session:
        """
        创建新会话。
        
        Args:
            user_id: 用户 ID
            case_id: 案件 ID（同时用作 thread_id）
            metadata: 可选扩展字段（如 {"graph_name": "QuickQueryGraph"}）
            expires_in_seconds: 可选过期时间（秒），None 表示永不过期
        
        Returns:
            Session: 新创建的会话对象（已持久化）
        
        Raises:
            sqlalchemy.exc.IntegrityError: 如果 session_id 冲突（极低概率）
        """
        session_id = str(uuid4())
        thread_id = case_id  # 契约：thread_id == case_id
        
        expires_at = None
        if expires_in_seconds is not None:
            expires_at = datetime.utcnow() + timedelta(seconds=expires_in_seconds)
        
        session = Session(
            session_id=session_id,
            user_id=user_id,
            case_id=case_id,
            thread_id=thread_id,
            metadata=metadata or {},
            expires_at=expires_at,
        )
        
        self.db.add(session)
        await self.db.flush()  # 获取自动生成的 created_at/updated_at
        await self.db.refresh(session)
        return session
    
    async def get_session(self, session_id: str) -> Optional[Session]:
        """
        根据 session_id 查询会话。
        
        Args:
            session_id: 会话 UUID
        
        Returns:
            Session 或 None（不存在或已过期）
        """
        stmt = (
            select(Session)
            .where(Session.session_id == session_id)
            .where(
                (Session.expires_at.is_(None)) | (Session.expires_at > datetime.utcnow())
            )
        )
        result = await self.db.execute(stmt)
        return result.scalar_one_or_none()
    
    async def list_sessions_by_case(
        self,
        case_id: str,
        *,
        include_expired: bool = False,
    ) -> list[Session]:
        """
        列出某案件的所有会话。
        
        Args:
            case_id: 案件 ID
            include_expired: 是否包含已过期会话（默认 False）
        
        Returns:
            Session 列表（按 created_at DESC 排序）
        """
        stmt = select(Session).where(Session.case_id == case_id)
        
        if not include_expired:
            stmt = stmt.where(
                (Session.expires_at.is_(None)) | (Session.expires_at > datetime.utcnow())
            )
        
        stmt = stmt.order_by(Session.created_at.desc())
        result = await self.db.execute(stmt)
        return list(result.scalars().all())
    
    async def update_metadata(
        self,
        session_id: str,
        metadata: dict,
        *,
        merge: bool = True,
    ) -> Optional[Session]:
        """
        更新会话元数据。
        
        Args:
            session_id: 会话 UUID
            metadata: 新元数据
            merge: True=合并现有 metadata，False=覆盖
        
        Returns:
            更新后的 Session 或 None（不存在）
        """
        session = await self.get_session(session_id)
        if session is None:
            return None
        
        if merge:
            session.metadata.update(metadata)
        else:
            session.metadata = metadata
        
        session.updated_at = datetime.utcnow()
        await self.db.flush()
        await self.db.refresh(session)
        return session
    
    async def delete_session(self, session_id: str) -> bool:
        """
        删除会话（软删除：设置 expires_at 为过去时间）。
        
        Args:
            session_id: 会话 UUID
        
        Returns:
            True=删除成功，False=不存在
        """
        stmt = (
            update(Session)
            .where(Session.session_id == session_id)
            .values(expires_at=datetime.utcnow())
        )
        result = await self.db.execute(stmt)
        return result.rowcount > 0
    
    async def cleanup_expired_sessions(self) -> int:
        """
        清理已过期会话（物理删除）。
        
        Returns:
            删除的会话数量
        
        推荐在后台定时任务中调用（如每天凌晨）。
        """
        stmt = delete(Session).where(
            Session.expires_at.isnot(None),
            Session.expires_at < datetime.utcnow(),
        )
        result = await self.db.execute(stmt)
        return result.rowcount
```

### 4.3 SQLAlchemy 异步用法对齐

**参考 `core/database.py` 模式**:
```python
# 使用示例（在 FastAPI route 中）
from core.database import get_db_session
from services.session_service import SessionService

@router.post("/sessions/create")
async def create_session_endpoint(user_id: str, case_id: str):
    async with get_db_session() as db:
        service = SessionService(db)
        session = await service.create_session(user_id=user_id, case_id=case_id)
        return {"session_id": session.session_id, "thread_id": session.thread_id}
```

**关键点**:
- ✅ 使用 `async with get_db_session() as db` 自动管理事务
- ✅ 所有数据库操作使用 `await`
- ✅ 查询用 `select()` + `await db.execute(stmt)`
- ✅ 更新用 `update()` / `delete()` + `await db.execute(stmt)`
- ✅ `db.add()` + `await db.flush()` + `await db.refresh()` 获取服务器默认值

### 4.4 models/session.py 定义

```python
# models/session.py
"""SQLAlchemy model for sessions table."""

from datetime import datetime
from typing import Optional

from sqlalchemy import Column, Text, DateTime, Index
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import declarative_base

Base = declarative_base()


class Session(Base):
    __tablename__ = "sessions"
    
    session_id = Column(Text, primary_key=True)
    user_id = Column(Text, nullable=False)
    case_id = Column(Text, nullable=False)
    thread_id = Column(Text, nullable=False)
    metadata = Column(JSONB, nullable=False, server_default="{}")
    created_at = Column(DateTime(timezone=True), nullable=False, server_default="now()")
    updated_at = Column(DateTime(timezone=True), nullable=False, server_default="now()")
    expires_at = Column(DateTime(timezone=True), nullable=True)
    
    __table_args__ = (
        Index("idx_sessions_case", "case_id"),
        Index("idx_sessions_user", "user_id"),
        Index("idx_sessions_thread", "thread_id"),
    )
```

---

## 5. models/states.py 最少 TypedDict 定义

**文件职责**: 定义 LangGraph 图的状态类型（用于 `StateGraph[<State>]`）。

### 5.1 QuickQueryState（M4.1 QuickQueryGraph 必需）

```python
# models/states.py
"""LangGraph state type definitions."""

from typing import TypedDict, Optional, Any


class QuickQueryState(TypedDict, total=False):
    """
    QuickQueryGraph 的状态定义。
    
    total=False 表示所有字段可选（LangGraph 允许部分状态更新）。
    """
    
    # 输入
    query: str                      # 用户查询文本
    case_id: str                    # 案件 ID
    thread_id: str                  # LangGraph 线程 ID（== case_id）
    
    # 中间状态
    parsed_intent: Optional[str]    # 意图识别结果（如 "get_case_brief"）
    mcp_tool: Optional[str]         # 选定的 MCP 工具名
    mcp_params: Optional[dict]      # MCP 工具参数
    
    # 输出
    result: Optional[Any]           # 最终结果（MCP 响应或错误信息）
    error: Optional[str]            # 错误消息（如果流程失败）
    
    # 元数据
    metadata: dict[str, Any]        # 扩展字段（如耗时、缓存命中）
```

### 5.2 可选占位状态（M4.2+ 其他图）

```python
class ReportGenerationState(TypedDict, total=False):
    """报告生成图状态（M4.3）。"""
    case_id: str
    thread_id: str
    report_type: str  # "analysis" | "fund_trace"
    sections: list[dict]  # 报告分段内容
    final_report: Optional[str]
    metadata: dict[str, Any]


class ChatbotState(TypedDict, total=False):
    """聊天机器人图状态（M4.4）。"""
    thread_id: str
    messages: list[dict]  # 对话历史
    current_query: str
    current_response: Optional[str]
    tools_used: list[str]
    metadata: dict[str, Any]


class SOPExecutionState(TypedDict, total=False):
    """SOP 执行图状态（M4.5）。"""
    thread_id: str
    sop_id: str
    current_step: int
    step_results: list[dict]
    final_output: Optional[Any]
    metadata: dict[str, Any]
```

**设计原则**:
- ✅ **所有状态包含 `thread_id`** — 用于 checkpoint 恢复
- ✅ **`total=False`** — LangGraph 支持增量状态更新
- ✅ **包含 `metadata` 字段** — 存储非核心数据（耗时、调试信息）
- ✅ **区分输入/中间/输出字段** — 便于节点职责划分

---

## 6. 单测与集成测试列表

### 6.1 pytest markers 定义

**文件**: `pytest.ini`（已存在，需添加 M3 相关 markers）

```ini
[pytest]
markers =
    unit: 单元测试（无外部依赖，fast）
    integration: 集成测试（需要真实数据库）
    checkpointer: checkpoint 相关测试（需要 PostgreSQL）
    session: session_service 相关测试（需要 PostgreSQL）
    slow: 慢速测试（>5 秒）
```

### 6.2 单元测试（`tests/unit/`）

#### 6.2.1 `tests/unit/core/test_checkpointer.py`

```python
"""单元测试：core/checkpointer.py"""
import pytest
from unittest.mock import patch, MagicMock

@pytest.mark.unit
def test_get_checkpointer_singleton():
    """测试 get_checkpointer() 返回单例。"""
    # Mock PostgresSaver.from_conn_string
    # 验证多次调用返回同一对象

@pytest.mark.unit
def test_get_checkpoint_config():
    """测试 get_checkpoint_config() 返回正确格式。"""
    from core.checkpointer import get_checkpoint_config
    config = get_checkpoint_config("case-123")
    assert config == {"configurable": {"thread_id": "case-123"}}

@pytest.mark.unit
def test_dispose_checkpointer():
    """测试 dispose_checkpointer() 清理全局变量。"""
    # 验证 _checkpointer 被设为 None
```

#### 6.2.2 `tests/unit/services/test_session_service_unit.py`

```python
"""单元测试：services/session_service.py（mock DB）"""
import pytest
from unittest.mock import AsyncMock

@pytest.mark.unit
@pytest.mark.asyncio
async def test_create_session_generates_uuid():
    """测试 create_session() 生成唯一 session_id。"""
    # Mock AsyncSession
    # 验证生成的 session_id 是合法 UUID

@pytest.mark.unit
@pytest.mark.asyncio
async def test_get_session_filters_expired():
    """测试 get_session() 过滤过期会话。"""
    # Mock 返回 expired session
    # 验证返回 None
```

### 6.3 集成测试（`tests/integration/`）

#### 6.3.1 `tests/integration/test_checkpointer_integration.py`

```python
"""集成测试：checkpointer + 真实 PostgreSQL"""
import pytest
from langgraph.graph import StateGraph
from core.checkpointer import get_checkpointer, get_checkpoint_config
from models.states import QuickQueryState

@pytest.mark.integration
@pytest.mark.checkpointer
def test_checkpointer_setup_creates_table():
    """测试 checkpointer.setup() 确保表存在。"""
    checkpointer = get_checkpointer()
    # 验证 checkpoints 表存在（查询 pg_tables）

@pytest.mark.integration
@pytest.mark.checkpointer
@pytest.mark.asyncio
async def test_checkpoint_save_and_load():
    """测试保存和恢复 checkpoint。"""
    # 创建简单图
    graph = StateGraph(QuickQueryState)
    graph.add_node("test_node", lambda x: {"result": "ok"})
    graph.set_entry_point("test_node")
    graph.set_finish_point("test_node")
    
    checkpointer = get_checkpointer()
    compiled = graph.compile(checkpointer=checkpointer)
    
    # 第一次调用：保存 checkpoint
    config = get_checkpoint_config("test-thread-1")
    result1 = await compiled.ainvoke({"query": "test"}, config)
    
    # 第二次调用：恢复 checkpoint（验证状态延续）
    result2 = await compiled.ainvoke({"query": "test2"}, config)
    
    # 验证两次调用使用同一 thread

@pytest.mark.integration
@pytest.mark.checkpointer
@pytest.mark.slow
def test_checkpoint_with_missing_type_column():
    """测试在缺少 type 列时的回退行为。"""
    # 临时删除 type 列（使用临时测试库）
    # 验证 LangGraph 是否能正常写入
```

#### 6.3.2 `tests/integration/test_session_service_integration.py`

```python
"""集成测试：session_service + 真实 PostgreSQL"""
import pytest
from datetime import datetime, timedelta
from core.database import get_db_session
from services.session_service import SessionService

@pytest.mark.integration
@pytest.mark.session
@pytest.mark.asyncio
async def test_create_and_get_session():
    """测试创建和查询会话。"""
    async with get_db_session() as db:
        service = SessionService(db)
        
        # 创建
        session = await service.create_session(
            user_id="u1", case_id="c1", metadata={"test": True}
        )
        assert session.thread_id == "c1"
        
        # 查询
        fetched = await service.get_session(session.session_id)
        assert fetched.session_id == session.session_id

@pytest.mark.integration
@pytest.mark.session
@pytest.mark.asyncio
async def test_list_sessions_by_case():
    """测试按案件查询会话列表。"""
    async with get_db_session() as db:
        service = SessionService(db)
        
        # 创建同一案件的多个会话
        await service.create_session(user_id="u1", case_id="c100")
        await service.create_session(user_id="u2", case_id="c100")
        
        sessions = await service.list_sessions_by_case("c100")
        assert len(sessions) == 2

@pytest.mark.integration
@pytest.mark.session
@pytest.mark.asyncio
async def test_cleanup_expired_sessions():
    """测试清理过期会话。"""
    async with get_db_session() as db:
        service = SessionService(db)
        
        # 创建已过期会话
        await service.create_session(
            user_id="u1", case_id="c1", expires_in_seconds=-3600
        )
        
        count = await service.cleanup_expired_sessions()
        assert count >= 1

@pytest.mark.integration
@pytest.mark.session
@pytest.mark.asyncio
async def test_thread_id_equals_case_id_contract():
    """测试 thread_id == case_id 契约。"""
    async with get_db_session() as db:
        service = SessionService(db)
        session = await service.create_session(user_id="u1", case_id="c999")
        
        assert session.thread_id == session.case_id == "c999"
```

### 6.4 测试数据库配置

**文件**: `tests/conftest.py`（已存在，需添加 M3 fixtures）

```python
"""pytest fixtures for M3 tests."""
import pytest
from sqlalchemy.ext.asyncio import create_async_engine, AsyncSession
from core.database import Base

@pytest.fixture(scope="session")
def test_db_url():
    """测试数据库 URL（使用独立测试库或 Docker 容器）。"""
    return "postgresql+asyncpg://b221:test@localhost:5433/221b_agent_test"

@pytest.fixture(scope="function")
async def db_session(test_db_url):
    """每个测试函数的独立数据库会话（自动回滚）。"""
    engine = create_async_engine(test_db_url)
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)
    
    async with AsyncSession(engine) as session:
        yield session
        await session.rollback()
    
    await engine.dispose()
```

### 6.5 运行测试命令

```bash
# 只运行单元测试（快速，无需数据库）
pytest -m unit

# 运行所有 M3 相关集成测试（需要 PG 5433）
pytest -m "integration and (checkpointer or session)"

# 运行单个测试文件
pytest tests/integration/test_session_service_integration.py -v

# 覆盖率报告
pytest --cov=core/checkpointer --cov=services/session_service --cov-report=html
```

---

## 7. 实施检查清单

### 7.1 前置条件（M1 已完成）
- [x] PostgreSQL Agent DB (port 5433) 运行中
- [x] alembic 001 迁移已执行（checkpoints/sessions/conversations 表存在）
- [x] `config/settings.py` 定义 `agent_db_url_sync`
- [x] `core/database.py` 提供 async SQLAlchemy 工具

### 7.2 M3 实施步骤

#### 阶段 1：表结构兼容（1 小时）
- [ ] 创建 `alembic/versions/002_add_checkpoint_type.py`
  ```python
  def upgrade():
      op.add_column('checkpoints', sa.Column('type', sa.Text(), nullable=True))
  ```
- [ ] 执行迁移：`alembic upgrade head`
- [ ] 验证：`psql -h localhost -p 5433 -U b221 -d 221b_agent -c "\d checkpoints"`

#### 阶段 2：checkpointer 核心（2 小时）
- [ ] 实现 `core/checkpointer.py`（3 个函数）
- [ ] 编写单元测试 `tests/unit/core/test_checkpointer.py`
- [ ] 编写集成测试 `tests/integration/test_checkpointer_integration.py`
- [ ] 运行测试：`pytest -m checkpointer`

#### 阶段 3：session_service（3 小时）
- [ ] 创建 `models/session.py`（SQLAlchemy model）
- [ ] 实现 `services/session_service.py`（6 个方法）
- [ ] 编写单元测试 `tests/unit/services/test_session_service_unit.py`
- [ ] 编写集成测试 `tests/integration/test_session_service_integration.py`
- [ ] 运行测试：`pytest -m session`

#### 阶段 4：状态定义（1 小时）
- [ ] 创建 `models/states.py`
- [ ] 定义 `QuickQueryState` + 4 个占位状态
- [ ] 添加类型提示验证（mypy）

#### 阶段 5：文档与验收（1 小时）
- [ ] 更新 `README.md`（新增 M3 完成状态）
- [ ] 在 `.env.example` 中添加 M3 相关注释
- [ ] 运行完整测试套件：`pytest -m "unit or integration"`
- [ ] 生成覆盖率报告：`pytest --cov --cov-report=html`

### 7.3 验收标准

- [ ] 所有单元测试通过（`pytest -m unit`）
- [ ] 所有集成测试通过（`pytest -m integration`，需 PG 5433）
- [ ] 测试覆盖率 ≥ 85%（`core/checkpointer.py` + `services/session_service.py`）
- [ ] `get_checkpointer()` 能返回可用的 `PostgresSaver`
- [ ] 能创建会话并验证 `thread_id == case_id`
- [ ] 能保存和恢复 LangGraph checkpoint（使用简单测试图）
- [ ] 文档清晰说明 M4 如何使用 checkpointer 和 session_service

---

## 8. 与 M4 的衔接

**M3 交付物**（供 M4 使用）:
1. `core/checkpointer.py` → M4 图编译时：
   ```python
   from core.checkpointer import get_checkpointer, get_checkpoint_config
   
   graph = StateGraph(QuickQueryState)
   # ... 添加节点
   compiled = graph.compile(checkpointer=get_checkpointer())
   
   # 调用时传递 config
   result = await compiled.ainvoke(state, get_checkpoint_config(case_id))
   ```

2. `services/session_service.py` → M4 在 `/query` 端点中：
   ```python
   async with get_db_session() as db:
       service = SessionService(db)
       session = await service.create_session(user_id=user_id, case_id=case_id)
       
       # 使用 session.thread_id 调用图
       config = get_checkpoint_config(session.thread_id)
       result = await graph.ainvoke(input_state, config)
   ```

3. `models/states.py` → M4 图定义时：
   ```python
   from models.states import QuickQueryState
   
   graph = StateGraph(QuickQueryState)
   ```

**M4 不实施的部分**（M3 职责边界）:
- ❌ 不修改 `api/query.py`（M3 不涉及路由逻辑）
- ❌ 不实现具体的图节点（`nodes/` 目录在 M4）
- ❌ 不实现 MCP client 调用（M2 已完成，M4 整合）

---

## 9. 风险与缓解措施

### 9.1 LangGraph 版本兼容性风险

**风险**: LangGraph 0.3+ 可能引入 async checkpointer，导致 `PostgresSaver` API 变更。

**缓解**:
1. 在 `requirements.txt` 中锁定版本：`langgraph>=0.2.0,<0.3.0`
2. M3 文档明确标注适配版本（0.2.x）
3. 预留升级迁移文档（当 0.3 稳定后）

### 9.2 checkpoints 表 type 列缺失风险

**风险**: 如果不执行 002 迁移，LangGraph 写入可能失败。

**缓解**:
1. **推荐方案**: M3 实施前强制执行 002 迁移
2. **应急方案**: 在 `core/checkpointer.py` 中捕获 `psycopg.ProgrammingError` 并回退到只写核心字段
3. 集成测试覆盖"缺少 type 列"场景

### 9.3 同步 checkpointer 阻塞风险

**风险**: `PostgresSaver` 是同步对象，在 async FastAPI 中可能阻塞事件循环。

**缓解**:
1. LangGraph 0.2.x 的 `graph.ainvoke()` 内部使用线程池调用同步 checkpointer（已优化）
2. 如果 M5 性能测试发现瓶颈，考虑：
   - 升级到 LangGraph 0.3+ 的 async checkpointer
   - 或使用 `asyncio.to_thread()` 包装同步调用

### 9.4 会话过期清理策略风险

**风险**: 未清理的过期会话占用存储空间。

**缓解**:
1. 提供 `cleanup_expired_sessions()` 方法
2. 在 M6（后台任务）中添加定时清理任务（如每天凌晨 2 点）
3. 推荐设置合理的 `expires_in_seconds`（如 7 天）

---

## 10. 参考资料

- [LangGraph 0.2.x Checkpointer 文档](https://langchain-ai.github.io/langgraph/reference/checkpoints/#postgres)
- [SQLAlchemy 2.0 Async 文档](https://docs.sqlalchemy.org/en/20/orm/extensions/asyncio.html)
- [221b-langgraph-implementation-plan.md](./221b-langgraph-implementation-plan.md) — 总体架构
- [alembic/versions/001_initial_schema.py](../alembic/versions/001_initial_schema.py) — 现有表结构
- [Go agent_client.go](../../221b-go/internal/data/agent_client.go) — thread_id 契约来源

---

**文档状态**: ✅ 技术规格完成，待 M3 实施验证  
**下一步**: 执行 7.2 节的实施步骤，完成后更新 `docs/IMPLEMENTATION_SUMMARY.md`
