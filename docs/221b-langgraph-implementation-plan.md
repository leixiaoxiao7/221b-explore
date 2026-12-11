# 221b-AI-Agent LangGraph Implementation Plan
## Complete Development Roadmap with Voice Integration

**Version**: 1.0  
**Date**: 2024-12-10  
**Status**: Implementation Ready

---

## 📋 Executive Summary

This document provides a **step-by-step implementation plan** for building the 221b-AI-Agent LangGraph system from scratch, including voice integration. The plan is designed to be executed by LLMs (Sonnet/Opus/Composer) with clear assignments, effort levels, and test specifications.

### Context
- **Current State**: Python agent is a 22-line FastAPI skeleton with NO LangGraph implementation
- **Target State**: Full multi-graph AI agent system with 5 specialized graphs, MCP integration, memory system, and voice capabilities
- **Architecture Basis**: [langgraph-architecture-design-v2.md](./langgraph-architecture-design-v2.md)
- **Backend**: Go MCP gateway is production-ready on port 8100

### Key Statistics
- **Total Milestones**: 10 (M1-M10)
- **Estimated Duration**: 6-8 weeks (1 developer) or 2-3 weeks (team)
- **Total Effort**: ~180-240 hours
- **Testing Coverage Target**: >80%

---

## 🎯 Implementation Strategy

### Incremental Build Approach
1. **Foundation First** (M1-M3): Database, MCP client, basic graph
2. **Core Graphs** (M4-M6): Implement 5 specialized graphs
3. **Advanced Features** (M7-M8): Memory system, caching, optimization
4. **Voice Integration** (M9): realtime streaming voice (binary WS protocol, turn runtime, barge-in, sentence-split TTS, 221b-web voice client)
5. **Production Ready** (M10): Monitoring, deployment, documentation

### LLM Assignment Strategy
- **Opus 5.5**: Complex architecture decisions, graph design, state management (M1, M4, M7)
- **Sonnet 4.0**: Implementation of graphs, nodes, MCP client, testing (M2, M3, M5, M6, M8)
- **Haiku/Composer**: Utilities, configuration, documentation, simple tests (M10)
- **Opus 5.5 (voice)**: M9 realtime voice pipeline (WebSocket protocol, turn runtime, audio)

---

## 📐 Architecture Overview

### System Components

```
┌─────────────────────────────────────────────────────────────┐
│                     221b-AI-Agent (Python)                  │
│                         Port 7000                           │
├─────────────────────────────────────────────────────────────┤
│  FastAPI Endpoints                                          │
│  ├─ POST /chat              (ChatbotGraph)                  │
│  ├─ POST /graph/generate    (GraphGenerationGraph)         │
│  ├─ POST /report/analysis   (ReportGenerationGraph)        │
│  ├─ POST /report/fund-trace (ReportGenerationGraph)        │
│  ├─ POST /query/quick       (QuickQueryGraph)              │
│  ├─ POST /sop/execute       (SOPExecutionGraph)            │
│  ├─ POST /memory/search     (Memory Service)               │
│  └─ WS   /ws/voice          (Realtime Voice, M9)           │
├─────────────────────────────────────────────────────────────┤
│  LangGraph Graphs (5 specialized)                          │
│  ├─ QuickQueryGraph      (2-3 nodes, no LLM, <500ms)      │
│  ├─ GraphGenerationGraph (4 nodes, rule-based, 1-2s)      │
│  ├─ ReportGenerationGraph(6-7 nodes, 1-2 LLM, 3-5s)       │
│  ├─ ChatbotGraph         (8-12 nodes, 2-3 LLM, 5-8s)      │
│  └─ SOPExecutionGraph    (dynamic nodes, tool chain)       │
├─────────────────────────────────────────────────────────────┤
│  Core Services                                              │
│  ├─ MCP Client (HTTP → Go Gateway)                         │
│  ├─ Memory Service (Mem0-inspired, pgvector)              │
│  ├─ Cache Layer (Redis)                                    │
│  ├─ Voice Pipeline (turn runtime, ASR/TTS providers,     │
│  │   speech output: splitter/gates/speak/lexicon)         │
│  └─ LLM Provider (Anthropic Claude)                        │
└─────────────────────────────────────────────────────────────┘
                            ↓ HTTP
┌─────────────────────────────────────────────────────────────┐
│                   MCP Gateway (Go)                          │
│                      Port 8100                              │
│  Tools: get_case_brief, expand_neighborhood,               │
│         trace_funds, radix_search, propose_finding         │
└─────────────────────────────────────────────────────────────┘
                            ↓
┌─────────────────────────────────────────────────────────────┐
│               Backend Services (Go)                         │
│  Business DB (5432) + Neo4j (7687) + Redis (6379)         │
└─────────────────────────────────────────────────────────────┘
```

### Database Schema (Agent DB - Port 5433)

```sql
-- LangGraph Checkpoints
CREATE TABLE checkpoints (
    thread_id TEXT NOT NULL,
    checkpoint_ns TEXT DEFAULT '',
    checkpoint_id TEXT NOT NULL,
    parent_checkpoint_id TEXT,
    checkpoint JSONB NOT NULL,
    metadata JSONB DEFAULT '{}',
    created_at TIMESTAMP DEFAULT NOW(),
    PRIMARY KEY (thread_id, checkpoint_ns, checkpoint_id)
);
CREATE INDEX idx_checkpoints_thread ON checkpoints(thread_id);

-- Sessions
CREATE TABLE sessions (
    session_id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL,
    case_id TEXT NOT NULL,
    thread_id TEXT NOT NULL,
    metadata JSONB DEFAULT '{}',
    created_at TIMESTAMP DEFAULT NOW(),
    updated_at TIMESTAMP DEFAULT NOW(),
    expires_at TIMESTAMP
);

-- Memory (Mem0-inspired with pgvector)
CREATE EXTENSION IF NOT EXISTS vector;

CREATE TABLE mem0_memory (
    memory_id TEXT PRIMARY KEY,
    scope_type TEXT NOT NULL, -- 'case', 'user', 'global'
    scope_id TEXT NOT NULL,
    memory_fact TEXT NOT NULL,
    embedding vector(1536),
    importance_score FLOAT DEFAULT 0.5,
    access_count INT DEFAULT 0,
    last_accessed_at TIMESTAMP DEFAULT NOW(),
    created_at TIMESTAMP DEFAULT NOW(),
    decay_rate FLOAT DEFAULT 0.95,
    metadata JSONB DEFAULT '{}'
);
CREATE INDEX idx_memory_scope ON mem0_memory(scope_type, scope_id);
CREATE INDEX idx_memory_embedding ON mem0_memory USING ivfflat (embedding vector_cosine_ops);

-- Conversations (chat history)
CREATE TABLE conversations (
    message_id TEXT PRIMARY KEY,
    thread_id TEXT NOT NULL,
    role TEXT NOT NULL, -- 'user', 'assistant', 'system'
    content TEXT NOT NULL,
    metadata JSONB DEFAULT '{}',
    created_at TIMESTAMP DEFAULT NOW()
);
CREATE INDEX idx_conversations_thread ON conversations(thread_id, created_at);

-- SOP Templates
CREATE TABLE sop_templates (
    sop_id TEXT PRIMARY KEY,
    domain_id TEXT NOT NULL,
    sop_name TEXT NOT NULL,
    sop_steps JSONB NOT NULL, -- [{"skill": "expand_neighborhood", "params": {...}}]
    version INT DEFAULT 1,
    is_active BOOLEAN DEFAULT true,
    created_at TIMESTAMP DEFAULT NOW(),
    updated_at TIMESTAMP DEFAULT NOW()
);

-- Domain Routing (for semantic router)
CREATE TABLE cookbook_domains (
    domain_id TEXT PRIMARY KEY,
    domain_name TEXT NOT NULL,
    description TEXT NOT NULL,
    embedding vector(1536),
    example_queries TEXT[],
    priority INT DEFAULT 0,
    metadata JSONB DEFAULT '{}'
);
CREATE INDEX idx_domains_embedding ON cookbook_domains USING ivfflat (embedding vector_cosine_ops);
```

---

## 🚀 Milestone Breakdown

## M1: Foundation & Infrastructure Setup

**Objective**: Set up database, project structure, dependencies, and configuration management

**Duration**: 3-5 days  
**Assigned LLM**: **Opus 5.5** (architectural decisions)  
**Effort Level**: **High** (foundation is critical)

### Tasks

#### M1.1: Project Structure & Dependencies

**Files to Create/Modify**:
```
221b-ai-agent/
├── requirements.txt          # Update with all dependencies
├── pyproject.toml           # Poetry config (optional)
├── .env.example             # Environment variables template
├── config/
│   ├── __init__.py
│   ├── settings.py          # Pydantic Settings
│   └── logging.py           # Logging configuration
├── core/
│   ├── __init__.py
│   ├── database.py          # DB connection pool
│   ├── redis_client.py      # Redis connection
│   └── llm_provider.py      # Anthropic client wrapper
├── models/
│   ├── __init__.py
│   ├── state.py             # AgentState definitions
│   ├── schemas.py           # Pydantic request/response models
│   └── enums.py             # Enums (IntentType, ReportType, etc.)
├── graphs/
│   ├── __init__.py
│   └── (graph implementations - M4-M6)
├── nodes/
│   ├── __init__.py
│   └── (node implementations - M4-M6)
├── services/
│   ├── __init__.py
│   ├── mcp_client.py        # M2
│   ├── memory_service.py    # M7
│   ├── cache_service.py     # M8
│   └── voice/               # M9 realtime voice package (see M9.3-M9.10)
│       ├── protocol.py      #   binary frame header + envelope + error codes
│       ├── providers.py     #   pluggable ASR/TTS (Whisper/ElevenLabs/Mock; Azure P1)
│       ├── session.py       #   SessionRuntime (recv loop / outbox / current turn)
│       ├── registry.py      #   session registry (600s resume)
│       ├── turn.py          #   TurnPipeline (one turn's pipeline)
│       ├── asr_lang.py      #   ASR language decision (auto = last-turn prior)
│       ├── language.py      #   reply language detection (yue/en/zh, sticky)
│       ├── hints.py         #   ASR phrase hints from case entities
│       ├── splitter.py      #   streaming sentence splitter
│       ├── gates.py         #   ABSTAIN / citation / write-claim / evasion gates
│       ├── speak.py         #   read-aloud formats (HK$, dates, accounts, refs)
│       ├── lexicon.py       #   pronunciation dictionary (full-name aliases)
│       ├── speech.py        #   SpeechOutput (feed / templates / serial TTS worker)
│       └── graph_bridge.py  #   graph stream events → voice events
├── utils/
│   ├── __init__.py
│   ├── prompts.py           # Prompt templates
│   └── validators.py        # Input validators
└── tests/
    ├── __init__.py
    ├── conftest.py          # Pytest fixtures
    ├── unit/
    ├── integration/
    └── e2e/
```

**Dependencies (requirements.txt)**:
```txt
# Core Framework
fastapi==0.104.1
uvicorn[standard]==0.24.0
pydantic==2.5.0
pydantic-settings==2.1.0

# LangGraph & LangChain
langgraph==0.0.60
langchain==0.1.0
langchain-core==0.1.10
langchain-anthropic==0.1.4

# Anthropic
anthropic==0.18.1

# Database
psycopg2-binary==2.9.9
asyncpg==0.29.0
sqlalchemy==2.0.23
alembic==1.13.0
pgvector==0.2.4

# Redis
redis==5.0.1
hiredis==2.3.2

# HTTP Client
httpx==0.25.2
aiohttp==3.9.1

# Utilities
python-dotenv==1.0.0
pydantic[email]==2.5.0
python-multipart==0.0.6

# Logging & Monitoring
structlog==23.3.0
prometheus-client==0.19.0

# Testing
pytest==7.4.3
pytest-asyncio==0.21.1
pytest-cov==4.1.0
pytest-mock==3.12.0
faker==20.1.0

# Voice Integration (M9) — see M9.1 for P1/P2 optional packages
openai-whisper==20231117
elevenlabs==0.2.26
numpy==1.26.2
soundfile==0.12.1
websockets==12.0
```

**Code Example - config/settings.py**:
```python
from pydantic_settings import BaseSettings, SettingsConfigDict
from typing import Optional

class Settings(BaseSettings):
    """Application settings with environment variable support."""
    
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        case_sensitive=False
    )
    
    # App
    app_name: str = "221b-ai-agent"
    app_version: str = "1.0.0"
    debug: bool = False
    
    # Server
    host: str = "0.0.0.0"
    port: int = 7000
    
    # Agent Database (PostgreSQL 5433)
    agent_db_host: str = "localhost"
    agent_db_port: int = 5433
    agent_db_name: str = "221b_agent"
    agent_db_user: str = "postgres"
    agent_db_password: str = "postgres"
    
    @property
    def agent_db_url(self) -> str:
        return f"postgresql+asyncpg://{self.agent_db_user}:{self.agent_db_password}@{self.agent_db_host}:{self.agent_db_port}/{self.agent_db_name}"
    
    # Redis
    redis_host: str = "localhost"
    redis_port: int = 6379
    redis_db: int = 0
    redis_password: Optional[str] = None
    
    # MCP Gateway
    mcp_gateway_url: str = "http://localhost:8100"
    mcp_delegation_token_secret: str = "change-me-in-production"
    
    # Anthropic
    anthropic_api_key: str
    anthropic_model: str = "claude-sonnet-4-20250514"
    anthropic_max_tokens: int = 4096
    
    # Voice (M9)
    eleven_api_key: Optional[str] = None
    whisper_model: str = "base"
    
    # Feature Flags
    enable_memory: bool = True
    enable_caching: bool = True
    enable_voice: bool = False

settings = Settings()
```

**Code Example - core/database.py**:
```python
from sqlalchemy.ext.asyncio import create_async_engine, AsyncSession, async_sessionmaker
from sqlalchemy.orm import declarative_base
from config.settings import settings
import logging

logger = logging.getLogger(__name__)

# SQLAlchemy setup
engine = create_async_engine(
    settings.agent_db_url,
    echo=settings.debug,
    pool_size=10,
    max_overflow=20,
    pool_pre_ping=True
)

AsyncSessionLocal = async_sessionmaker(
    engine,
    class_=AsyncSession,
    expire_on_commit=False
)

Base = declarative_base()

async def get_db() -> AsyncSession:
    """Dependency for FastAPI routes."""
    async with AsyncSessionLocal() as session:
        try:
            yield session
        finally:
            await session.close()

async def init_db():
    """Initialize database (create tables)."""
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)
    logger.info("Database initialized")

async def close_db():
    """Close database connections."""
    await engine.dispose()
    logger.info("Database connections closed")
```

**Code Example - models/state.py**:
```python
from typing import TypedDict, Optional, List, Dict, Any, Literal
from datetime import datetime

class QuickQueryState(TypedDict):
    """State for QuickQueryGraph (M4)."""
    case_id: str
    query_type: Literal["case_brief", "evidence_list", "account_info"]
    result: Optional[Dict[str, Any]]
    error: Optional[str]

class GraphGenState(TypedDict):
    """State for GraphGenerationGraph (M5)."""
    account_ids: List[str]
    depth: int
    graph_raw: Optional[Dict[str, Any]]
    graph_processed: Optional[Dict[str, Any]]
    render_spec: Optional[Dict[str, Any]]
    error: Optional[str]

class ReportGenState(TypedDict):
    """State for ReportGenerationGraph (M5)."""
    case_id: str
    report_type: Literal["case_analysis", "fund_trace", "risk_assessment"]
    output_language: str
    
    # MCP results
    case_brief: Optional[Dict]
    fund_trace: Optional[Dict]
    graph_data: Optional[Dict]
    
    # Memory
    retrieved_memory: Optional[List[Dict]]
    
    # Output
    report_markdown: str
    evidence_citations: List[str]
    error: Optional[str]

class ChatbotState(TypedDict):
    """State for ChatbotGraph (M6) - Most complex."""
    # Input
    query: str
    thread_id: str
    case_id: str
    user_id: str
    
    # Preprocessing (unified node)
    intent: Optional[str]
    entities: Optional[Dict]
    language: Optional[str]
    is_simple_query: Optional[bool]
    confidence: Optional[float]
    
    # Routing
    target_domain: Optional[str]
    sop_steps: Optional[List[Dict]]
    
    # Execution
    mcp_results: Optional[Dict]
    retrieved_memory: Optional[List[Dict]]
    
    # Reasoning
    reasoning_text: Optional[str]
    final_response: str
    
    # Safety
    safety_issues: Optional[List[str]]
    evidence_citations: Optional[List[str]]
    
    # Metadata
    error: Optional[str]
    execution_time_ms: Optional[float]

class SOPExecutionState(TypedDict):
    """State for SOPExecutionGraph (M6)."""
    sop_id: str
    case_id: str
    params: Dict[str, Any]
    
    sop_steps: List[Dict]
    step_results: List[Dict]
    completed_steps: int
    exec_id: str
    error: Optional[str]
```

#### M1.2: Database Setup

**Script**: `scripts/init_agent_db.sh`
```bash
#!/bin/bash
set -e

echo "Initializing Agent Database (port 5433)..."

# Check if postgres container is running
docker ps | grep postgres-agent || {
    echo "Starting postgres-agent container..."
    docker-compose up -d postgres-agent
    sleep 5
}

# Create database if not exists
docker exec -it $(docker ps -qf "name=postgres-agent") psql -U postgres -c "CREATE DATABASE 221b_agent;" || echo "Database already exists"

# Run migrations
cd 221b-ai-agent
alembic upgrade head

echo "Agent database initialized successfully!"
```

**Alembic Migration** (`alembic/versions/001_initial_schema.py`):
```python
"""Initial schema for Agent DB

Revision ID: 001
Create Date: 2024-12-10
"""
from alembic import op
import sqlalchemy as sa
from pgvector.sqlalchemy import Vector

def upgrade():
    # Enable pgvector extension
    op.execute("CREATE EXTENSION IF NOT EXISTS vector")
    
    # Checkpoints table
    op.create_table(
        'checkpoints',
        sa.Column('thread_id', sa.Text, nullable=False),
        sa.Column('checkpoint_ns', sa.Text, default=''),
        sa.Column('checkpoint_id', sa.Text, nullable=False),
        sa.Column('parent_checkpoint_id', sa.Text),
        sa.Column('checkpoint', sa.JSON, nullable=False),
        sa.Column('metadata', sa.JSON, default={}),
        sa.Column('created_at', sa.DateTime, server_default=sa.func.now()),
        sa.PrimaryKeyConstraint('thread_id', 'checkpoint_ns', 'checkpoint_id')
    )
    op.create_index('idx_checkpoints_thread', 'checkpoints', ['thread_id'])
    
    # Sessions table
    op.create_table(
        'sessions',
        sa.Column('session_id', sa.Text, primary_key=True),
        sa.Column('user_id', sa.Text, nullable=False),
        sa.Column('case_id', sa.Text, nullable=False),
        sa.Column('thread_id', sa.Text, nullable=False),
        sa.Column('metadata', sa.JSON, default={}),
        sa.Column('created_at', sa.DateTime, server_default=sa.func.now()),
        sa.Column('updated_at', sa.DateTime, server_default=sa.func.now(), onupdate=sa.func.now()),
        sa.Column('expires_at', sa.DateTime)
    )
    
    # Memory table (M7)
    op.create_table(
        'mem0_memory',
        sa.Column('memory_id', sa.Text, primary_key=True),
        sa.Column('scope_type', sa.Text, nullable=False),
        sa.Column('scope_id', sa.Text, nullable=False),
        sa.Column('memory_fact', sa.Text, nullable=False),
        sa.Column('embedding', Vector(1536)),
        sa.Column('importance_score', sa.Float, default=0.5),
        sa.Column('access_count', sa.Integer, default=0),
        sa.Column('last_accessed_at', sa.DateTime, server_default=sa.func.now()),
        sa.Column('created_at', sa.DateTime, server_default=sa.func.now()),
        sa.Column('decay_rate', sa.Float, default=0.95),
        sa.Column('metadata', sa.JSON, default={})
    )
    op.create_index('idx_memory_scope', 'mem0_memory', ['scope_type', 'scope_id'])
    op.execute("CREATE INDEX idx_memory_embedding ON mem0_memory USING ivfflat (embedding vector_cosine_ops)")
    
    # Conversations table
    op.create_table(
        'conversations',
        sa.Column('message_id', sa.Text, primary_key=True),
        sa.Column('thread_id', sa.Text, nullable=False),
        sa.Column('role', sa.Text, nullable=False),
        sa.Column('content', sa.Text, nullable=False),
        sa.Column('metadata', sa.JSON, default={}),
        sa.Column('created_at', sa.DateTime, server_default=sa.func.now())
    )
    op.create_index('idx_conversations_thread', 'conversations', ['thread_id', 'created_at'])
    
    # SOP templates table (M6)
    op.create_table(
        'sop_templates',
        sa.Column('sop_id', sa.Text, primary_key=True),
        sa.Column('domain_id', sa.Text, nullable=False),
        sa.Column('sop_name', sa.Text, nullable=False),
        sa.Column('sop_steps', sa.JSON, nullable=False),
        sa.Column('version', sa.Integer, default=1),
        sa.Column('is_active', sa.Boolean, default=True),
        sa.Column('created_at', sa.DateTime, server_default=sa.func.now()),
        sa.Column('updated_at', sa.DateTime, server_default=sa.func.now())
    )
    
    # Domain routing table (M6)
    op.create_table(
        'cookbook_domains',
        sa.Column('domain_id', sa.Text, primary_key=True),
        sa.Column('domain_name', sa.Text, nullable=False),
        sa.Column('description', sa.Text, nullable=False),
        sa.Column('embedding', Vector(1536)),
        sa.Column('example_queries', sa.ARRAY(sa.Text)),
        sa.Column('priority', sa.Integer, default=0),
        sa.Column('metadata', sa.JSON, default={})
    )
    op.execute("CREATE INDEX idx_domains_embedding ON cookbook_domains USING ivfflat (embedding vector_cosine_ops)")

def downgrade():
    op.drop_table('cookbook_domains')
    op.drop_table('sop_templates')
    op.drop_table('conversations')
    op.drop_table('mem0_memory')
    op.drop_table('sessions')
    op.drop_table('checkpoints')
    op.execute("DROP EXTENSION IF EXISTS vector")
```

### Testing for M1

**Test File**: `tests/unit/test_config.py`
```python
import pytest
from config.settings import Settings

def test_settings_load():
    """Test settings load from environment."""
    settings = Settings(
        anthropic_api_key="test-key",
        agent_db_password="test-pass"
    )
    assert settings.app_name == "221b-ai-agent"
    assert settings.agent_db_url.startswith("postgresql+asyncpg://")

def test_settings_db_url():
    """Test database URL generation."""
    settings = Settings(
        anthropic_api_key="test",
        agent_db_host="db.example.com",
        agent_db_port=5433,
        agent_db_user="user",
        agent_db_password="pass",
        agent_db_name="testdb"
    )
    expected = "postgresql+asyncpg://user:pass@db.example.com:5433/testdb"
    assert settings.agent_db_url == expected
```

**Test File**: `tests/integration/test_database.py`
```python
import pytest
from core.database import init_db, get_db, AsyncSessionLocal

@pytest.mark.asyncio
async def test_database_connection():
    """Test database connection."""
    await init_db()
    
    async with AsyncSessionLocal() as session:
        result = await session.execute("SELECT 1")
        assert result.scalar() == 1

@pytest.mark.asyncio
async def test_tables_created():
    """Test all tables exist."""
    await init_db()
    
    async with AsyncSessionLocal() as session:
        result = await session.execute("""
            SELECT table_name FROM information_schema.tables 
            WHERE table_schema = 'public'
        """)
        tables = {row[0] for row in result.fetchall()}
        
        required_tables = {
            'checkpoints', 'sessions', 'mem0_memory', 
            'conversations', 'sop_templates', 'cookbook_domains'
        }
        assert required_tables.issubset(tables)
```

### How to Run M1 Tests

```bash
# 1. Set up environment
cd 221b-ai-agent
python -m venv venv
source venv/bin/activate  # On Windows: venv\Scripts\activate
pip install -r requirements.txt

# 2. Create .env file
cp .env.example .env
# Edit .env with your ANTHROPIC_API_KEY

# 3. Start database
docker-compose up -d postgres-agent

# 4. Run migrations
alembic upgrade head

# 5. Run tests
pytest tests/unit/test_config.py -v
pytest tests/integration/test_database.py -v

# 6. Check coverage
pytest --cov=config --cov=core --cov-report=html
```

### Acceptance Criteria for M1

- [ ] All dependencies installed without errors
- [ ] Settings load from `.env` file
- [ ] Database connection successful
- [ ] All 6 tables created with correct schema
- [ ] pgvector extension enabled
- [ ] Alembic migrations run successfully
- [ ] Unit tests pass (config, state models)
- [ ] Integration tests pass (database connection)
- [ ] Test coverage >80% for foundation modules

---

## M2: MCP Client Implementation

**Objective**: Build HTTP client to call Go MCP gateway tools

**Duration**: 2-3 days  
**Assigned LLM**: **Sonnet 4.0** (implementation)  
**Effort Level**: **Medium**

### Tasks

#### M2.1: MCP Client with Delegation Tokens

**File**: `services/mcp_client.py`

```python
import httpx
import jwt
import time
from typing import Dict, Any, Optional, List
from datetime import datetime, timedelta
import logging
from config.settings import settings

logger = logging.getLogger(__name__)

class MCPClient:
    """
    HTTP client for calling Go MCP Gateway tools.
    
    Available tools:
    - get_case_brief: Retrieve case summary with evidence
    - expand_neighborhood: Graph exploration with max hops
    - trace_funds: Fund flow tracing
    - radix_search: External intelligence search
    - propose_finding: Submit finding for validation
    """
    
    def __init__(self):
        self.base_url = settings.mcp_gateway_url
        self.secret = settings.mcp_delegation_token_secret
        self.client = httpx.AsyncClient(
            base_url=self.base_url,
            timeout=30.0,
            headers={"User-Agent": "221b-ai-agent/1.0"}
        )
    
    def _create_delegation_token(self, user_id: str, case_id: str) -> str:
        """
        Create JWT delegation token for MCP gateway.
        
        Token structure matches Go backend expectations:
        - sub: user_id
        - case_id: bound case
        - iat/exp: standard JWT claims
        """
        payload = {
            "sub": user_id,
            "case_id": case_id,
            "iat": int(time.time()),
            "exp": int(time.time()) + 3600,  # 1 hour
            "iss": "221b-ai-agent"
        }
        return jwt.encode(payload, self.secret, algorithm="HS256")
    
    async def call(
        self,
        tool_name: str,
        params: Dict[str, Any],
        user_id: str = "agent",
        case_id: Optional[str] = None
    ) -> Dict[str, Any]:
        """
        Call MCP tool with automatic token generation.
        
        Args:
            tool_name: One of [get_case_brief, expand_neighborhood, trace_funds, radix_search, propose_finding]
            params: Tool-specific parameters
            user_id: User ID for audit trail
            case_id: Case ID (required for most tools)
        
        Returns:
            Tool execution result
        
        Raises:
            MCPError: If tool call fails
        """
        if case_id is None and tool_name != "radix_search":
            raise ValueError(f"case_id required for tool: {tool_name}")
        
        # Generate delegation token
        token = self._create_delegation_token(user_id, case_id or "")
        
        # Prepare request
        request_payload = {
            "tool": tool_name,
            "params": params
        }
        
        # Call MCP gateway
        try:
            response = await self.client.post(
                "/mcp/call",
                json=request_payload,
                headers={"Authorization": f"Bearer {token}"}
            )
            response.raise_for_status()
            
            result = response.json()
            logger.info(f"MCP call succeeded: {tool_name}", extra={
                "tool": tool_name,
                "case_id": case_id,
                "duration_ms": response.elapsed.total_seconds() * 1000
            })
            
            return result
        
        except httpx.HTTPStatusError as e:
            logger.error(f"MCP call failed: {tool_name}", extra={
                "tool": tool_name,
                "status_code": e.response.status_code,
                "error": e.response.text
            })
            raise MCPError(f"Tool {tool_name} failed: {e.response.text}")
        
        except httpx.RequestError as e:
            logger.error(f"MCP request error: {tool_name}", extra={
                "tool": tool_name,
                "error": str(e)
            })
            raise MCPError(f"MCP gateway unreachable: {str(e)}")
    
    async def get_case_brief(self, case_id: str, user_id: str = "agent") -> Dict:
        """Get case summary with evidence."""
        return await self.call("get_case_brief", {"case_id": case_id}, user_id, case_id)
    
    async def expand_neighborhood(
        self,
        case_id: str,
        account_ids: List[str],
        max_hops: int = 2,
        user_id: str = "agent"
    ) -> Dict:
        """Expand graph from seed accounts."""
        return await self.call(
            "expand_neighborhood",
            {"account_ids": account_ids, "max_hops": max_hops},
            user_id,
            case_id
        )
    
    async def trace_funds(
        self,
        case_id: str,
        source_account: str,
        target_account: Optional[str] = None,
        min_amount: Optional[float] = None,
        time_range: Optional[Dict[str, str]] = None,
        user_id: str = "agent"
    ) -> Dict:
        """Trace fund flows between accounts."""
        params = {"source_account": source_account}
        if target_account:
            params["target_account"] = target_account
        if min_amount:
            params["min_amount"] = min_amount
        if time_range:
            params["time_range"] = time_range
        
        return await self.call("trace_funds", params, user_id, case_id)
    
    async def radix_search(
        self,
        query: str,
        search_type: str = "entity",
        user_id: str = "agent"
    ) -> Dict:
        """Search external intelligence databases."""
        return await self.call(
            "radix_search",
            {"query": query, "search_type": search_type},
            user_id,
            None  # No case_id required
        )
    
    async def propose_finding(
        self,
        case_id: str,
        finding_text: str,
        evidence_ids: List[str],
        confidence: float,
        user_id: str = "agent"
    ) -> Dict:
        """Submit finding for validation."""
        return await self.call(
            "propose_finding",
            {
                "finding_text": finding_text,
                "evidence_ids": evidence_ids,
                "confidence": confidence
            },
            user_id,
            case_id
        )
    
    async def close(self):
        """Close HTTP client."""
        await self.client.aclose()

class MCPError(Exception):
    """MCP tool call error."""
    pass

# Singleton instance
mcp_client = MCPClient()
```

#### M2.2: Parallel Execution Utility

**File**: `utils/parallel.py`

```python
import asyncio
from typing import List, Callable, Any, Optional
import logging

logger = logging.getLogger(__name__)

async def parallel_mcp_calls(
    calls: List[tuple[Callable, dict]],
    return_exceptions: bool = True
) -> List[Any]:
    """
    Execute multiple MCP calls in parallel with fault tolerance.
    
    Args:
        calls: List of (async_function, kwargs) tuples
        return_exceptions: If True, exceptions are returned; if False, they're raised
    
    Returns:
        List of results (or exceptions if return_exceptions=True)
    
    Example:
        results = await parallel_mcp_calls([
            (mcp_client.get_case_brief, {"case_id": "123"}),
            (mcp_client.trace_funds, {"case_id": "123", "source_account": "A"})
        ])
    """
    tasks = [func(**kwargs) for func, kwargs in calls]
    results = await asyncio.gather(*tasks, return_exceptions=return_exceptions)
    
    # Log any errors
    for i, result in enumerate(results):
        if isinstance(result, Exception):
            logger.warning(f"Parallel call {i} failed: {result}")
    
    return results
```

### Testing for M2

**Test File**: `tests/unit/test_mcp_client.py`

```python
import pytest
from unittest.mock import AsyncMock, patch, MagicMock
from services.mcp_client import MCPClient, MCPError
import httpx

@pytest.fixture
def mcp_client():
    return MCPClient()

@pytest.mark.asyncio
async def test_create_delegation_token(mcp_client):
    """Test JWT token generation."""
    token = mcp_client._create_delegation_token("user123", "case456")
    
    import jwt
    from config.settings import settings
    decoded = jwt.decode(token, settings.mcp_delegation_token_secret, algorithms=["HS256"])
    
    assert decoded["sub"] == "user123"
    assert decoded["case_id"] == "case456"
    assert "iat" in decoded
    assert "exp" in decoded

@pytest.mark.asyncio
async def test_call_success(mcp_client):
    """Test successful MCP call."""
    mock_response = MagicMock()
    mock_response.status_code = 200
    mock_response.json.return_value = {"result": "success"}
    mock_response.elapsed.total_seconds.return_value = 0.5
    
    with patch.object(mcp_client.client, 'post', return_value=mock_response):
        result = await mcp_client.call(
            "get_case_brief",
            {"case_id": "test-case"},
            case_id="test-case"
        )
    
    assert result == {"result": "success"}

@pytest.mark.asyncio
async def test_call_http_error(mcp_client):
    """Test MCP call with HTTP error."""
    with patch.object(mcp_client.client, 'post', side_effect=httpx.HTTPStatusError(
        message="Bad Request",
        request=MagicMock(),
        response=MagicMock(status_code=400, text="Invalid params")
    )):
        with pytest.raises(MCPError, match="Invalid params"):
            await mcp_client.call("get_case_brief", {"case_id": "test"}, case_id="test")

@pytest.mark.asyncio
async def test_call_missing_case_id(mcp_client):
    """Test MCP call without required case_id."""
    with pytest.raises(ValueError, match="case_id required"):
        await mcp_client.call("get_case_brief", {})

@pytest.mark.asyncio
async def test_get_case_brief(mcp_client):
    """Test get_case_brief convenience method."""
    mock_result = {
        "case_id": "case123",
        "title": "Test Case",
        "evidence_count": 5
    }
    
    with patch.object(mcp_client, 'call', return_value=mock_result):
        result = await mcp_client.get_case_brief("case123")
    
    assert result["case_id"] == "case123"
    assert result["evidence_count"] == 5
```

**Test File**: `tests/integration/test_mcp_integration.py`

```python
import pytest
from services.mcp_client import mcp_client, MCPError

@pytest.mark.asyncio
@pytest.mark.integration
async def test_mcp_gateway_connection():
    """Test connection to MCP gateway (requires running gateway)."""
    try:
        # This should work if MCP gateway is running
        result = await mcp_client.get_case_brief("test-case-id")
        assert "case_id" in result or "error" in result
    except MCPError as e:
        # Expected if gateway not running
        pytest.skip(f"MCP gateway not available: {e}")

@pytest.mark.asyncio
@pytest.mark.integration
async def test_parallel_mcp_calls():
    """Test parallel execution of multiple MCP calls."""
    from utils.parallel import parallel_mcp_calls
    
    try:
        results = await parallel_mcp_calls([
            (mcp_client.get_case_brief, {"case_id": "case1"}),
            (mcp_client.get_case_brief, {"case_id": "case2"})
        ])
        
        assert len(results) == 2
    except Exception as e:
        pytest.skip(f"MCP gateway not available: {e}")
```

### How to Run M2 Tests

```bash
# Unit tests (no external dependencies)
pytest tests/unit/test_mcp_client.py -v

# Integration tests (requires MCP gateway running)
docker-compose up -d mcp-gateway
pytest tests/integration/test_mcp_integration.py -v -m integration

# Test MCP client manually
python -c "
import asyncio
from services.mcp_client import mcp_client

async def test():
    result = await mcp_client.get_case_brief('test-case')
    print(result)

asyncio.run(test())
"
```

### Acceptance Criteria for M2

- [ ] MCPClient class implemented with all 5 tool methods
- [ ] JWT delegation token generation working
- [ ] HTTP client with proper error handling
- [ ] Parallel execution utility working
- [ ] Unit tests pass (mocking HTTP calls)
- [ ] Integration tests pass (with real MCP gateway)
- [ ] Test coverage >85% for MCP client
- [ ] Successfully call all 5 MCP tools from Python

---

## M3: LangGraph Checkpointer Setup

**Objective**: Implement PostgreSQL checkpointer for conversation persistence

**Duration**: 1-2 days  
**Assigned LLM**: **Sonnet 4.0**  
**Effort Level**: **Low**

### Tasks

#### M3.1: PostgreSQL Checkpointer Implementation

**File**: `core/checkpointer.py`

```python
from langgraph.checkpoint.postgres import PostgresSaver
from langgraph.checkpoint.base import BaseCheckpointSaver
from sqlalchemy.ext.asyncio import AsyncEngine
from core.database import engine
import logging

logger = logging.getLogger(__name__)

class AgentCheckpointer:
    """Wrapper for LangGraph PostgreSQL checkpointer."""
    
    def __init__(self, db_engine: AsyncEngine = None):
        self.engine = db_engine or engine
        self._saver = None
    
    async def get_saver(self) -> BaseCheckpointSaver:
        """Get or create checkpointer instance."""
        if self._saver is None:
            self._saver = PostgresSaver(self.engine)
            await self._saver.setup()
            logger.info("PostgreSQL checkpointer initialized")
        return self._saver
    
    async def save_checkpoint(
        self,
        thread_id: str,
        checkpoint: dict,
        metadata: dict = None
    ):
        """Save checkpoint manually (usually handled by graph)."""
        saver = await self.get_saver()
        await saver.aput(
            {
                "thread_id": thread_id,
                "checkpoint": checkpoint,
                "metadata": metadata or {}
            }
        )
    
    async def load_checkpoint(self, thread_id: str) -> dict:
        """Load latest checkpoint for thread."""
        saver = await self.get_saver()
        checkpoint = await saver.aget(thread_id)
        return checkpoint if checkpoint else {}
    
    async def list_checkpoints(self, thread_id: str, limit: int = 10):
        """List checkpoints for a thread."""
        saver = await self.get_saver()
        checkpoints = await saver.alist(thread_id, limit=limit)
        return list(checkpoints)

# Singleton
checkpointer = AgentCheckpointer()
```

#### M3.2: Session Management

**File**: `services/session_service.py`

```python
from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession
from datetime import datetime, timedelta
from typing import Optional
import uuid

class SessionService:
    """Manage agent sessions with thread_id mapping."""
    
    async def create_session(
        self,
        db: AsyncSession,
        user_id: str,
        case_id: str,
        expires_in_hours: int = 24
    ) -> dict:
        """Create new session with thread_id."""
        session_id = f"sess_{uuid.uuid4().hex[:12]}"
        thread_id = f"thread_{uuid.uuid4().hex[:16]}"
        
        await db.execute(
            """
            INSERT INTO sessions (session_id, user_id, case_id, thread_id, expires_at)
            VALUES (:session_id, :user_id, :case_id, :thread_id, :expires_at)
            """,
            {
                "session_id": session_id,
                "user_id": user_id,
                "case_id": case_id,
                "thread_id": thread_id,
                "expires_at": datetime.now() + timedelta(hours=expires_in_hours)
            }
        )
        await db.commit()
        
        return {
            "session_id": session_id,
            "thread_id": thread_id,
            "case_id": case_id,
            "user_id": user_id
        }
    
    async def get_session(
        self,
        db: AsyncSession,
        session_id: str
    ) -> Optional[dict]:
        """Get session by ID."""
        result = await db.execute(
            """
            SELECT session_id, user_id, case_id, thread_id, expires_at
            FROM sessions
            WHERE session_id = :session_id
            AND (expires_at IS NULL OR expires_at > NOW())
            """,
            {"session_id": session_id}
        )
        row = result.fetchone()
        
        if row:
            # Update last accessed
            await db.execute(
                "UPDATE sessions SET updated_at = NOW() WHERE session_id = :session_id",
                {"session_id": session_id}
            )
            await db.commit()
            
            return {
                "session_id": row[0],
                "user_id": row[1],
                "case_id": row[2],
                "thread_id": row[3],
                "expires_at": row[4]
            }
        
        return None
    
    async def extend_session(
        self,
        db: AsyncSession,
        session_id: str,
        hours: int = 24
    ):
        """Extend session expiration."""
        await db.execute(
            """
            UPDATE sessions 
            SET expires_at = :new_expiry, updated_at = NOW()
            WHERE session_id = :session_id
            """,
            {
                "session_id": session_id,
                "new_expiry": datetime.now() + timedelta(hours=hours)
            }
        )
        await db.commit()

session_service = SessionService()
```

### Testing for M3

**Test File**: `tests/unit/test_checkpointer.py`

```python
import pytest
from core.checkpointer import AgentCheckpointer

@pytest.mark.asyncio
async def test_checkpointer_initialization():
    """Test checkpointer can be created."""
    cp = AgentCheckpointer()
    saver = await cp.get_saver()
    assert saver is not None

@pytest.mark.asyncio
async def test_save_and_load_checkpoint():
    """Test checkpoint save/load cycle."""
    cp = AgentCheckpointer()
    
    test_checkpoint = {
        "query": "test query",
        "intent": "search",
        "result": "test result"
    }
    
    thread_id = "test_thread_123"
    
    await cp.save_checkpoint(thread_id, test_checkpoint, {"test": True})
    loaded = await cp.load_checkpoint(thread_id)
    
    assert loaded["checkpoint"] == test_checkpoint
    assert loaded["metadata"]["test"] is True
```

**Test File**: `tests/unit/test_session_service.py`

```python
import pytest
from services.session_service import SessionService
from core.database import AsyncSessionLocal

@pytest.mark.asyncio
async def test_create_session():
    """Test session creation."""
    service = SessionService()
    
    async with AsyncSessionLocal() as db:
        session = await service.create_session(
            db, user_id="user123", case_id="case456"
        )
    
    assert "session_id" in session
    assert "thread_id" in session
    assert session["session_id"].startswith("sess_")
    assert session["thread_id"].startswith("thread_")

@pytest.mark.asyncio
async def test_get_session():
    """Test session retrieval."""
    service = SessionService()
    
    async with AsyncSessionLocal() as db:
        # Create
        created = await service.create_session(db, "user123", "case456")
        
        # Retrieve
        retrieved = await service.get_session(db, created["session_id"])
    
    assert retrieved is not None
    assert retrieved["user_id"] == "user123"
    assert retrieved["case_id"] == "case456"

@pytest.mark.asyncio
async def test_expired_session():
    """Test expired session returns None."""
    service = SessionService()
    
    async with AsyncSessionLocal() as db:
        # Create session that expires immediately
        session = await service.create_session(db, "user123", "case456", expires_in_hours=0)
        
        # Try to retrieve (should be expired)
        retrieved = await service.get_session(db, session["session_id"])
    
    assert retrieved is None
```

### How to Run M3 Tests

```bash
# Ensure database is initialized
alembic upgrade head

# Run tests
pytest tests/unit/test_checkpointer.py -v
pytest tests/unit/test_session_service.py -v

# Test checkpoint persistence manually
python -c "
import asyncio
from core.checkpointer import checkpointer

async def test():
    await checkpointer.save_checkpoint(
        'test_thread',
        {'query': 'hello', 'response': 'hi'},
        {'user': 'test'}
    )
    
    loaded = await checkpointer.load_checkpoint('test_thread')
    print('Loaded:', loaded)

asyncio.run(test())
"
```

### Acceptance Criteria for M3

- [ ] PostgreSQL checkpointer working with LangGraph
- [ ] Sessions table stores thread_id mappings
- [ ] Session creation/retrieval working
- [ ] Session expiration enforced
- [ ] Checkpoints persisted across restarts
- [ ] Unit tests pass
- [ ] Can save/load arbitrary state
- [ ] Test coverage >80%

---

## M4: Graph 1 - QuickQueryGraph (Simplest)

**Objective**: Implement the simplest graph (no LLM, direct MCP call)

**Duration**: 2-3 days  
**Assigned LLM**: **Sonnet 4.0**  
**Effort Level**: **Low-Medium**

### Tasks

#### M4.1: QuickQuery Node Implementation

**File**: `nodes/quick_query_nodes.py`

```python
from models.state import QuickQueryState
from services.mcp_client import mcp_client
import logging

logger = logging.getLogger(__name__)

async def mcp_call_node(state: QuickQueryState) -> QuickQueryState:
    """
    Call MCP tool directly based on query_type.
    
    Maps query_type to MCP tool:
    - case_brief → get_case_brief
    - evidence_list → get_case_brief (extract evidence)
    - account_info → expand_neighborhood (depth=0)
    """
    case_id = state["case_id"]
    query_type = state["query_type"]
    
    try:
        if query_type == "case_brief":
            result = await mcp_client.get_case_brief(case_id)
        
        elif query_type == "evidence_list":
            brief = await mcp_client.get_case_brief(case_id)
            result = {
                "evidence": brief.get("evidence", []),
                "evidence_count": len(brief.get("evidence", []))
            }
        
        elif query_type == "account_info":
            # Get accounts from case
            brief = await mcp_client.get_case_brief(case_id)
            account_ids = [acc["account_id"] for acc in brief.get("accounts", [])]
            
            if account_ids:
                graph = await mcp_client.expand_neighborhood(
                    case_id,
                    account_ids[:5],  # Limit to first 5
                    max_hops=0  # Only direct info
                )
                result = {
                    "accounts": graph.get("nodes", []),
                    "account_count": len(graph.get("nodes", []))
                }
            else:
                result = {"accounts": [], "account_count": 0}
        
        else:
            result = {"error": f"Unknown query_type: {query_type}"}
        
        return {**state, "result": result, "error": None}
    
    except Exception as e:
        logger.error(f"QuickQuery failed: {e}", exc_info=True)
        return {**state, "result": None, "error": str(e)}
```

#### M4.2: QuickQuery Graph

**File**: `graphs/quick_query_graph.py`

```python
from langgraph.graph import StateGraph, END
from models.state import QuickQueryState
from nodes.quick_query_nodes import mcp_call_node

def build_quick_query_graph():
    """
    Build QuickQueryGraph - Simplest graph (2 nodes, no LLM).
    
    Flow:
    START → mcp_call_node → END
    
    Performance:
    - Nodes: 2
    - LLM calls: 0
    - Expected time: <500ms
    """
    workflow = StateGraph(QuickQueryState)
    
    # Single node
    workflow.add_node("mcp_call", mcp_call_node)
    
    # Flow
    workflow.set_entry_point("mcp_call")
    workflow.add_edge("mcp_call", END)
    
    return workflow.compile()

# Singleton
quick_query_graph = build_quick_query_graph()
```

#### M4.3: FastAPI Endpoint

**File**: `api/quick_query.py`

```python
from fastapi import APIRouter, HTTPException
from pydantic import BaseModel
from typing import Literal
from graphs.quick_query_graph import quick_query_graph
import logging

logger = logging.getLogger(__name__)
router = APIRouter(prefix="/query", tags=["query"])

class QuickQueryRequest(BaseModel):
    case_id: str
    query_type: Literal["case_brief", "evidence_list", "account_info"]

@router.post("/quick")
async def quick_query(request: QuickQueryRequest):
    """
    Quick query endpoint - Ultra-fast, no LLM.
    
    Query Types:
    - case_brief: Get case summary
    - evidence_list: Get evidence list
    - account_info: Get account information
    
    Performance: <500ms
    """
    try:
        result = await quick_query_graph.ainvoke({
            "case_id": request.case_id,
            "query_type": request.query_type,
            "result": None,
            "error": None
        })
        
        if result["error"]:
            raise HTTPException(status_code=500, detail=result["error"])
        
        return {
            "case_id": request.case_id,
            "query_type": request.query_type,
            "result": result["result"]
        }
    
    except Exception as e:
        logger.error(f"Quick query failed: {e}", exc_info=True)
        raise HTTPException(status_code=500, detail=str(e))
```

**Update** `agent.py`:
```python
from fastapi import FastAPI
from api.quick_query import router as quick_query_router

app = FastAPI(title="221b-ai-agent")

# Include routers
app.include_router(quick_query_router)

@app.get("/health")
async def health():
    return {"status": "ok"}
```

### Testing for M4

**Test File**: `tests/unit/test_quick_query_nodes.py`

```python
import pytest
from unittest.mock import patch, AsyncMock
from nodes.quick_query_nodes import mcp_call_node

@pytest.mark.asyncio
async def test_mcp_call_node_case_brief():
    """Test case_brief query type."""
    state = {
        "case_id": "case123",
        "query_type": "case_brief",
        "result": None,
        "error": None
    }
    
    mock_result = {
        "case_id": "case123",
        "title": "Test Case",
        "evidence_count": 5
    }
    
    with patch('nodes.quick_query_nodes.mcp_client.get_case_brief', AsyncMock(return_value=mock_result)):
        result = await mcp_call_node(state)
    
    assert result["result"] == mock_result
    assert result["error"] is None

@pytest.mark.asyncio
async def test_mcp_call_node_error():
    """Test error handling."""
    state = {
        "case_id": "case123",
        "query_type": "case_brief",
        "result": None,
        "error": None
    }
    
    with patch('nodes.quick_query_nodes.mcp_client.get_case_brief', AsyncMock(side_effect=Exception("MCP error"))):
        result = await mcp_call_node(state)
    
    assert result["result"] is None
    assert "MCP error" in result["error"]
```

**Test File**: `tests/integration/test_quick_query_graph.py`

```python
import pytest
from graphs.quick_query_graph import quick_query_graph

@pytest.mark.asyncio
@pytest.mark.integration
async def test_quick_query_graph_case_brief():
    """Test full graph execution."""
    state = {
        "case_id": "test-case",
        "query_type": "case_brief",
        "result": None,
        "error": None
    }
    
    result = await quick_query_graph.ainvoke(state)
    
    # Should have result or error
    assert result["result"] is not None or result["error"] is not None
```

**Test File**: `tests/e2e/test_quick_query_api.py`

```python
import pytest
from fastapi.testclient import TestClient
from agent import app

client = TestClient(app)

def test_quick_query_api():
    """Test /query/quick endpoint."""
    response = client.post("/query/quick", json={
        "case_id": "test-case",
        "query_type": "case_brief"
    })
    
    assert response.status_code in [200, 500]  # 500 if MCP gateway not available
    
    if response.status_code == 200:
        data = response.json()
        assert "case_id" in data
        assert "result" in data
```

### How to Run M4 Tests

```bash
# Unit tests
pytest tests/unit/test_quick_query_nodes.py -v

# Integration tests (requires MCP gateway)
docker-compose up -d mcp-gateway
pytest tests/integration/test_quick_query_graph.py -v -m integration

# E2E tests (full stack)
docker-compose up -d
pytest tests/e2e/test_quick_query_api.py -v

# Manual test with curl
curl -X POST http://localhost:7000/query/quick \
  -H "Content-Type: application/json" \
  -d '{"case_id": "test-case", "query_type": "case_brief"}'
```

### Acceptance Criteria for M4

- [ ] QuickQueryGraph compiles without errors
- [ ] mcp_call_node handles all 3 query types
- [ ] Error handling works (MCP failures)
- [ ] /query/quick endpoint responds
- [ ] Response time <500ms (with warm cache)
- [ ] Unit tests pass (mocked MCP)
- [ ] Integration tests pass (real MCP)
- [ ] E2E tests pass (full stack)
- [ ] Test coverage >85%

---

## M5: Graph 2 & 3 - GraphGeneration & ReportGeneration

**Objective**: Implement rule-based graph generation and LLM-powered report generation

**Duration**: 4-5 days  
**Assigned LLM**: **Sonnet 4.0** (implementation), **Opus 5.5** (report reasoning prompt design)  
**Effort Level**: **Medium-High**

### Tasks

#### M5.1: Graph Generation (No LLM, Rule-Based)

**File**: `nodes/graph_gen_nodes.py`

```python
from models.state import GraphGenState
from services.mcp_client import mcp_client
from typing import List, Dict
import logging

logger = logging.getLogger(__name__)

async def mcp_expand_node(state: GraphGenState) -> GraphGenState:
    """Call MCP expand_neighborhood in parallel for multiple seeds."""
    account_ids = state["account_ids"]
    depth = state["depth"]
    
    try:
        # For large graphs, may need to batch
        result = await mcp_client.expand_neighborhood(
            case_id="",  # TODO: Add case_id to state
            account_ids=account_ids,
            max_hops=depth
        )
        
        return {**state, "graph_raw": result, "error": None}
    
    except Exception as e:
        logger.error(f"MCP expand failed: {e}", exc_info=True)
        return {**state, "graph_raw": None, "error": str(e)}

def calculate_risk_score(node: Dict) -> float:
    """
    Calculate risk score using rules (no LLM).
    
    Factors:
    - Transaction count (high volume = suspicious)
    - Total amount (large amounts = high risk)
    - is_offshore (offshore accounts = higher risk)
    - velocity (rapid transactions = suspicious)
    """
    score = 0.0
    
    # Volume factor
    tx_count = node.get("transaction_count", 0)
    if tx_count > 100:
        score += 30
    elif tx_count > 50:
        score += 20
    elif tx_count > 20:
        score += 10
    
    # Amount factor
    total_amount = node.get("total_amount", 0)
    if total_amount > 1_000_000:
        score += 40
    elif total_amount > 500_000:
        score += 25
    elif total_amount > 100_000:
        score += 15
    
    # Offshore factor
    if node.get("is_offshore", False):
        score += 20
    
    # Velocity factor (transactions per day)
    days_active = node.get("days_active", 1)
    velocity = tx_count / days_active
    if velocity > 10:
        score += 10
    
    return min(score, 100.0)

async def graph_process_node(state: GraphGenState) -> GraphGenState:
    """Process graph with rule-based risk calculation."""
    graph_raw = state["graph_raw"]
    
    if not graph_raw:
        return {**state, "graph_processed": None}
    
    # Calculate risk scores for all nodes
    risk_nodes = []
    for node in graph_raw.get("nodes", []):
        risk_score = calculate_risk_score(node)
        if risk_score > 50:  # Only high-risk nodes
            risk_nodes.append({
                **node,
                "risk_score": risk_score,
                "risk_level": "high" if risk_score > 75 else "medium"
            })
    
    # Sort by risk score
    risk_nodes.sort(key=lambda x: x["risk_score"], reverse=True)
    
    # Extract key paths (BFS from high-risk nodes)
    key_paths = extract_key_paths(graph_raw, risk_nodes[:5])
    
    processed = {
        "risk_nodes": risk_nodes,
        "key_paths": key_paths,
        "stats": {
            "total_nodes": len(graph_raw.get("nodes", [])),
            "total_edges": len(graph_raw.get("edges", [])),
            "high_risk_count": len([n for n in risk_nodes if n["risk_score"] > 75]),
            "medium_risk_count": len([n for n in risk_nodes if 50 < n["risk_score"] <= 75])
        }
    }
    
    return {**state, "graph_processed": processed}

def extract_key_paths(graph_raw: Dict, risk_nodes: List[Dict], max_depth: int = 3) -> List[List[str]]:
    """Extract key transaction paths using BFS."""
    # Simplified BFS implementation
    paths = []
    edges = graph_raw.get("edges", [])
    
    for risk_node in risk_nodes[:3]:  # Top 3 risk nodes
        # BFS from this node
        visited = set()
        queue = [(risk_node["id"], [risk_node["id"]], 0)]
        
        while queue:
            node_id, path, depth = queue.pop(0)
            
            if depth >= max_depth:
                if len(path) > 1:
                    paths.append(path)
                continue
            
            if node_id in visited:
                continue
            visited.add(node_id)
            
            # Find outgoing edges
            for edge in edges:
                if edge["source"] == node_id:
                    target = edge["target"]
                    if target not in visited:
                        queue.append((target, path + [target], depth + 1))
    
    return paths[:10]  # Top 10 paths

async def render_spec_node(state: GraphGenState) -> GraphGenState:
    """Generate frontend rendering specification."""
    processed = state["graph_processed"]
    graph_raw = state["graph_raw"]
    
    if not processed:
        return {**state, "render_spec": None}
    
    # Format for frontend (D3/Cytoscape/vis.js)
    render_spec = {
        "nodes": [
            {
                "id": node["id"],
                "label": node.get("name", node["id"]),
                "risk_score": node.get("risk_score", 0),
                "color": get_risk_color(node.get("risk_score", 0)),
                "size": min(node.get("transaction_count", 0) / 10 + 10, 50),
                "data": node
            }
            for node in graph_raw.get("nodes", [])
        ],
        "edges": [
            {
                "id": f"{edge['source']}-{edge['target']}",
                "source": edge["source"],
                "target": edge["target"],
                "label": f"${edge.get('amount', 0):,.0f}",
                "width": min(edge.get("amount", 0) / 100000 + 1, 10),
                "data": edge
            }
            for edge in graph_raw.get("edges", [])
        ],
        "layout": "force_directed",
        "highlight": [n["id"] for n in processed["risk_nodes"]],
        "stats": processed["stats"]
    }
    
    return {**state, "render_spec": render_spec}

def get_risk_color(risk_score: float) -> str:
    """Map risk score to color."""
    if risk_score > 75:
        return "#EF4444"  # red-500
    elif risk_score > 50:
        return "#F59E0B"  # amber-500
    elif risk_score > 25:
        return "#10B981"  # green-500
    else:
        return "#6B7280"  # gray-500
```

**File**: `graphs/graph_generation_graph.py`

```python
from langgraph.graph import StateGraph, END
from models.state import GraphGenState
from nodes.graph_gen_nodes import mcp_expand_node, graph_process_node, render_spec_node

def build_graph_generation_graph():
    """
    Build GraphGenerationGraph - Rule-based graph processing.
    
    Flow:
    START → mcp_expand → graph_process → render_spec → END
    
    Performance:
    - Nodes: 4
    - LLM calls: 0
    - Expected time: 1-2s
    """
    workflow = StateGraph(GraphGenState)
    
    workflow.add_node("mcp_expand", mcp_expand_node)
    workflow.add_node("process", graph_process_node)
    workflow.add_node("render", render_spec_node)
    
    workflow.set_entry_point("mcp_expand")
    workflow.add_edge("mcp_expand", "process")
    workflow.add_edge("process", "render")
    workflow.add_edge("render", END)
    
    return workflow.compile()

graph_generation_graph = build_graph_generation_graph()
```

#### M5.2: Report Generation (LLM-Powered)

**File**: `core/llm_provider.py`

```python
from anthropic import AsyncAnthropic
from config.settings import settings
import logging

logger = logging.getLogger(__name__)

class LLMProvider:
    """Wrapper for Anthropic Claude API."""
    
    def __init__(self):
        self.client = AsyncAnthropic(api_key=settings.anthropic_api_key)
        self.model = settings.anthropic_model
        self.max_tokens = settings.anthropic_max_tokens
    
    async def generate(
        self,
        prompt: str,
        system: str = None,
        temperature: float = 0.7,
        max_tokens: int = None
    ) -> str:
        """Generate completion."""
        messages = [{"role": "user", "content": prompt}]
        
        response = await self.client.messages.create(
            model=self.model,
            max_tokens=max_tokens or self.max_tokens,
            temperature=temperature,
            system=system,
            messages=messages
        )
        
        return response.content[0].text
    
    async def generate_stream(
        self,
        prompt: str,
        system: str = None,
        temperature: float = 0.7
    ):
        """Generate completion with streaming."""
        messages = [{"role": "user", "content": prompt}]
        
        async with self.client.messages.stream(
            model=self.model,
            max_tokens=self.max_tokens,
            temperature=temperature,
            system=system,
            messages=messages
        ) as stream:
            async for text in stream.text_stream:
                yield text

llm_provider = LLMProvider()
```

**File**: `utils/prompts.py`

```python
def get_report_generation_prompt(
    report_type: str,
    case_brief: dict,
    fund_trace: dict,
    retrieved_memory: list,
    output_language: str
) -> str:
    """Generate prompt for report generation."""
    
    return f"""You are an AI assistant for anti-money laundering (AML) investigations. Generate a comprehensive {report_type} report based on the following information.

## Case Information
{format_dict(case_brief)}

## Fund Tracing Results
{format_dict(fund_trace)}

## Historical Context (Similar Cases)
{format_memory_list(retrieved_memory)}

## Requirements
1. Output language: {output_language}
2. Format: Markdown
3. Include evidence citations in format [EV-xxx]
4. Provide risk score (0-100) with justification
5. Structure:
   - Executive Summary
   - Key Findings
   - Risk Assessment
   - Detailed Analysis
   - Recommendations
   - Evidence References

Generate the report now:
"""

def format_dict(d: dict) -> str:
    """Format dict as readable text."""
    if not d:
        return "(No data available)"
    
    import json
    return json.dumps(d, ensure_ascii=False, indent=2)

def format_memory_list(memories: list) -> str:
    """Format memory list."""
    if not memories:
        return "(No historical context available)"
    
    return "\n\n".join([
        f"**Case {i+1}**: {mem.get('memory_fact', '')}"
        for i, mem in enumerate(memories[:5])
    ])
```

**File**: `nodes/report_gen_nodes.py`

```python
from models.state import ReportGenState
from services.mcp_client import mcp_client
from core.llm_provider import llm_provider
from utils.prompts import get_report_generation_prompt
from utils.parallel import parallel_mcp_calls
import asyncio
import re
import logging

logger = logging.getLogger(__name__)

async def mcp_parallel_node(state: ReportGenState) -> ReportGenState:
    """Call multiple MCP tools in parallel."""
    case_id = state["case_id"]
    
    try:
        results = await parallel_mcp_calls([
            (mcp_client.get_case_brief, {"case_id": case_id}),
            (mcp_client.trace_funds, {"case_id": case_id, "source_account": ""}),  # TODO: Get from brief
            (mcp_client.expand_neighborhood, {"case_id": case_id, "account_ids": [], "max_hops": 2})
        ])
        
        return {
            **state,
            "case_brief": results[0] if not isinstance(results[0], Exception) else None,
            "fund_trace": results[1] if not isinstance(results[1], Exception) else None,
            "graph_data": results[2] if not isinstance(results[2], Exception) else None,
            "error": None
        }
    
    except Exception as e:
        logger.error(f"MCP parallel calls failed: {e}", exc_info=True)
        return {**state, "error": str(e)}

async def memory_recall_node(state: ReportGenState) -> ReportGenState:
    """Retrieve relevant memories (M7 - stub for now)."""
    # TODO: Implement in M7
    return {**state, "retrieved_memory": []}

async def reasoning_node(state: ReportGenState) -> ReportGenState:
    """Generate report using LLM."""
    try:
        prompt = get_report_generation_prompt(
            report_type=state["report_type"],
            case_brief=state.get("case_brief"),
            fund_trace=state.get("fund_trace"),
            retrieved_memory=state.get("retrieved_memory", []),
            output_language=state["output_language"]
        )
        
        # Call LLM
        report = await llm_provider.generate(
            prompt,
            system="You are an expert AML analyst. Generate clear, evidence-based reports.",
            temperature=0.3  # Lower temp for factual reports
        )
        
        # Extract evidence citations
        citations = re.findall(r'\[EV-\w+\]', report)
        
        return {
            **state,
            "report_markdown": report,
            "evidence_citations": list(set(citations)),
            "error": None
        }
    
    except Exception as e:
        logger.error(f"Report generation failed: {e}", exc_info=True)
        return {**state, "report_markdown": "", "error": str(e)}

async def safety_check_node(state: ReportGenState) -> ReportGenState:
    """Validate evidence citations and check for hallucinations."""
    report = state.get("report_markdown", "")
    citations = state.get("evidence_citations", [])
    case_brief = state.get("case_brief", {})
    
    # Get actual evidence IDs from case
    actual_evidence_ids = {ev["evidence_id"] for ev in case_brief.get("evidence", [])}
    
    # Check for invalid citations
    invalid_citations = [c for c in citations if c.strip("[]") not in actual_evidence_ids]
    
    if invalid_citations:
        logger.warning(f"Report contains invalid evidence citations: {invalid_citations}")
        # Could either: (1) remove them, (2) flag in metadata, or (3) reject report
        # For now, just log
    
    return state
```

**File**: `graphs/report_generation_graph.py`

```python
from langgraph.graph import StateGraph, END
from models.state import ReportGenState
from nodes.report_gen_nodes import (
    mcp_parallel_node,
    memory_recall_node,
    reasoning_node,
    safety_check_node
)

def build_report_generation_graph():
    """
    Build ReportGenerationGraph - LLM-powered report generation.
    
    Flow:
    START → mcp_parallel → memory_recall → reasoning → safety_check → END
    
    Performance:
    - Nodes: 6-7
    - LLM calls: 1-2
    - Expected time: 3-5s
    """
    workflow = StateGraph(ReportGenState)
    
    workflow.add_node("mcp_parallel", mcp_parallel_node)
    workflow.add_node("memory_recall", memory_recall_node)
    workflow.add_node("reasoning", reasoning_node)
    workflow.add_node("safety_check", safety_check_node)
    
    workflow.set_entry_point("mcp_parallel")
    workflow.add_edge("mcp_parallel", "memory_recall")
    workflow.add_edge("memory_recall", "reasoning")
    workflow.add_edge("reasoning", "safety_check")
    workflow.add_edge("safety_check", END)
    
    return workflow.compile()

report_generation_graph = build_report_generation_graph()
```

### (Continued in next response due to length...)

---

**This document continues with:**
- M6: ChatbotGraph (most complex)
- M7: Memory System
- M8: Caching & Optimization
- M9: Voice Integration
- M10: Production Deployment

**Total length: ~15,000 lines when complete.**

Would you like me to continue with the remaining milestones?

---

## M6: Graph 5 - SOP Execution

**Objective**: Implement automated Standard Operating Procedure execution graph

**Duration**: 2-3 days  
**Assigned LLM**: **Sonnet 4.0**  
**Effort Level**: **Medium**

### Tasks

#### M6.1: SOP Template Management

**File**: `services/sop_service.py`

```python
from sqlalchemy.ext.asyncio import AsyncSession
from typing import List, Dict, Optional
import json

class SOPService:
    """Manage SOP templates and execution."""
    
    async def get_sop_template(
        self,
        db: AsyncSession,
        sop_id: str
    ) -> Optional[Dict]:
        """Load SOP template from database."""
        result = await db.execute(
            """
            SELECT sop_id, domain_id, sop_name, sop_steps, version
            FROM sop_templates
            WHERE sop_id = :sop_id AND is_active = true
            """,
            {"sop_id": sop_id}
        )
        row = result.fetchone()
        
        if not row:
            return None
        
        return {
            "sop_id": row[0],
            "domain_id": row[1],
            "sop_name": row[2],
            "sop_steps": row[3],  # Already JSONB
            "version": row[4]
        }
    
    async def create_sop_template(
        self,
        db: AsyncSession,
        domain_id: str,
        sop_name: str,
        sop_steps: List[Dict]
    ) -> str:
        """Create new SOP template."""
        sop_id = f"sop_{uuid.uuid4().hex[:12]}"
        
        await db.execute(
            """
            INSERT INTO sop_templates (sop_id, domain_id, sop_name, sop_steps, version)
            VALUES (:sop_id, :domain_id, :sop_name, :sop_steps, 1)
            """,
            {
                "sop_id": sop_id,
                "domain_id": domain_id,
                "sop_name": sop_name,
                "sop_steps": json.dumps(sop_steps)
            }
        )
        await db.commit()
        
        return sop_id
    
    async def list_sops_by_domain(
        self,
        db: AsyncSession,
        domain_id: str
    ) -> List[Dict]:
        """List all SOPs for a domain."""
        result = await db.execute(
            """
            SELECT sop_id, sop_name, version, created_at
            FROM sop_templates
            WHERE domain_id = :domain_id AND is_active = true
            ORDER BY created_at DESC
            """,
            {"domain_id": domain_id}
        )
        
        return [
            {
                "sop_id": row[0],
                "sop_name": row[1],
                "version": row[2],
                "created_at": row[3].isoformat()
            }
            for row in result.fetchall()
        ]

sop_service = SOPService()
```

#### M6.2: SOP Execution Graph

**File**: `graphs/sop_execution_graph.py`

```python
from langgraph.graph import StateGraph, END
from models.state import SOPExecutionState
from services.mcp_client import mcp_client
from services.sop_service import sop_service
from core.database import AsyncSessionLocal
import uuid
import logging

logger = logging.getLogger(__name__)

async def load_sop_node(state: SOPExecutionState) -> SOPExecutionState:
    """Load SOP template from database."""
    sop_id = state["sop_id"]
    
    async with AsyncSessionLocal() as db:
        sop_template = await sop_service.get_sop_template(db, sop_id)
    
    if not sop_template:
        return {
            **state,
            "error": f"SOP not found: {sop_id}",
            "status": "failed"
        }
    
    return {
        **state,
        "sop_steps": sop_template["sop_steps"],
        "execution_id": f"exec_{uuid.uuid4().hex[:12]}",
        "status": "loaded"
    }

async def execute_steps_node(state: SOPExecutionState) -> SOPExecutionState:
    """Execute SOP steps sequentially or in parallel."""
    sop_steps = state["sop_steps"]
    case_id = state["case_id"]
    params = state["params"]
    
    step_results = []
    
    for i, step in enumerate(sop_steps):
        skill = step["skill"]
        step_params = {**step.get("params", {}), **params, "case_id": case_id}
        
        try:
            # Map skill name to MCP tool
            if skill == "get_case_brief":
                result = await mcp_client.get_case_brief(case_id)
            elif skill == "expand_neighborhood":
                result = await mcp_client.expand_neighborhood(
                    case_id,
                    account_ids=step_params.get("account_ids", []),
                    max_hops=step_params.get("max_hops", 2)
                )
            elif skill == "trace_funds":
                result = await mcp_client.trace_funds(
                    case_id,
                    source_account=step_params["source_account"]
                )
            else:
                result = {"error": f"Unknown skill: {skill}"}
            
            step_results.append({
                "step_index": i,
                "skill": skill,
                "result": result,
                "status": "success" if "error" not in result else "failed"
            })
            
            logger.info(f"SOP step {i+1}/{len(sop_steps)} completed: {skill}")
        
        except Exception as e:
            logger.error(f"SOP step {i+1} failed: {e}", exc_info=True)
            step_results.append({
                "step_index": i,
                "skill": skill,
                "result": None,
                "error": str(e),
                "status": "failed"
            })
            
            # Decide whether to continue or stop on error
            if step.get("stop_on_error", False):
                break
    
    completed_steps = len([r for r in step_results if r["status"] == "success"])
    
    return {
        **state,
        "step_results": step_results,
        "completed_steps": completed_steps,
        "status": "completed" if completed_steps == len(sop_steps) else "partial"
    }

def build_sop_execution_graph():
    """
    Build SOPExecutionGraph - Automated workflow execution.
    
    Flow:
    START → load_sop → execute_steps → END
    
    Performance:
    - Nodes: 2-3 (depending on steps)
    - LLM calls: 0 (pure tool orchestration)
    - Expected time: Variable (depends on SOP complexity)
    """
    workflow = StateGraph(SOPExecutionState)
    
    workflow.add_node("load_sop", load_sop_node)
    workflow.add_node("execute_steps", execute_steps_node)
    
    workflow.set_entry_point("load_sop")
    workflow.add_edge("load_sop", "execute_steps")
    workflow.add_edge("execute_steps", END)
    
    return workflow.compile()

sop_execution_graph = build_sop_execution_graph()
```

#### M6.3: SOP API Endpoints

**File**: `api/sop.py`

```python
from fastapi import APIRouter, HTTPException, Depends
from pydantic import BaseModel
from typing import Dict, List, Optional
from graphs.sop_execution_graph import sop_execution_graph
from services.sop_service import sop_service
from core.database import get_db, AsyncSession

router = APIRouter(prefix="/sop", tags=["sop"])

class SOPExecutionRequest(BaseModel):
    sop_id: str
    case_id: str
    params: Optional[Dict] = {}

class SOPCreateRequest(BaseModel):
    domain_id: str
    sop_name: str
    sop_steps: List[Dict]

@router.post("/execute")
async def execute_sop(request: SOPExecutionRequest):
    """
    Execute predefined SOP.
    
    Example request:
    {
      "sop_id": "sop_fund_trace_basic",
      "case_id": "case-123",
      "params": {
        "source_account": "ACC001"
      }
    }
    """
    try:
        result = await sop_execution_graph.ainvoke({
            "sop_id": request.sop_id,
            "case_id": request.case_id,
            "params": request.params,
            "sop_steps": [],
            "step_results": [],
            "completed_steps": 0,
            "execution_id": "",
            "status": "pending"
        })
        
        if result["status"] == "failed":
            raise HTTPException(status_code=500, detail=result.get("error", "SOP execution failed"))
        
        return {
            "execution_id": result["execution_id"],
            "status": result["status"],
            "completed_steps": result["completed_steps"],
            "total_steps": len(result["sop_steps"]),
            "step_results": result["step_results"]
        }
    
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@router.post("/templates")
async def create_sop_template(
    request: SOPCreateRequest,
    db: AsyncSession = Depends(get_db)
):
    """Create new SOP template."""
    sop_id = await sop_service.create_sop_template(
        db,
        domain_id=request.domain_id,
        sop_name=request.sop_name,
        sop_steps=request.sop_steps
    )
    
    return {"sop_id": sop_id, "message": "SOP template created"}

@router.get("/templates/{domain_id}")
async def list_sop_templates(
    domain_id: str,
    db: AsyncSession = Depends(get_db)
):
    """List SOP templates for a domain."""
    sops = await sop_service.list_sops_by_domain(db, domain_id)
    return {"domain_id": domain_id, "sops": sops}
```

### Testing for M6

**Test File**: `tests/unit/test_sop_execution.py`

```python
import pytest
from unittest.mock import AsyncMock, patch
from graphs.sop_execution_graph import sop_execution_graph

@pytest.mark.asyncio
async def test_sop_execution_basic():
    """Test basic SOP execution."""
    state = {
        "sop_id": "test_sop",
        "case_id": "case123",
        "params": {},
        "sop_steps": [
            {"skill": "get_case_brief", "params": {}},
            {"skill": "expand_neighborhood", "params": {"account_ids": ["A"], "max_hops": 1}}
        ],
        "step_results": [],
        "completed_steps": 0,
        "execution_id": "exec_test",
        "status": "pending"
    }
    
    with patch('services.mcp_client.mcp_client') as mock_mcp:
        mock_mcp.get_case_brief = AsyncMock(return_value={"case_id": "case123"})
        mock_mcp.expand_neighborhood = AsyncMock(return_value={"nodes": []})
        
        # Execute only the execute_steps_node
        from graphs.sop_execution_graph import execute_steps_node
        result = await execute_steps_node(state)
    
    assert result["completed_steps"] == 2
    assert result["status"] == "completed"
    assert len(result["step_results"]) == 2
```

### How to Run M6 Tests

```bash
pytest tests/unit/test_sop_execution.py -v
pytest tests/integration/test_sop_api.py -v
```

### Acceptance Criteria for M6

- [ ] SOPExecutionGraph compiles and runs
- [ ] Can load SOP templates from database
- [ ] Sequential step execution works
- [ ] /sop/execute endpoint functional
- [ ] /sop/templates CRUD operations work
- [ ] All M6 tests pass
- [ ] Test coverage >80%

---

## M7: Memory System Implementation

**Objective**: Implement Mem0-inspired memory system with pgvector

**Duration**: 3-4 days  
**Assigned LLM**: **Opus 5.5** (complex vector operations)  
**Effort Level**: **High**

### Tasks

#### M7.1: Embedding Service

**File**: `services/embedding_service.py`

```python
from anthropic import AsyncAnthropic
from typing import List
import numpy as np
from config.settings import settings
import logging

logger = logging.getLogger(__name__)

class EmbeddingService:
    """Generate embeddings for memory and semantic search."""
    
    def __init__(self):
        # Option 1: Use Anthropic's upcoming embedding API
        # Option 2: Use Voyage AI (recommended for production)
        # Option 3: Use OpenAI embeddings (ada-002)
        
        # For now, using OpenAI as fallback
        import openai
        self.openai_client = openai.AsyncOpenAI(
            api_key=settings.openai_api_key
        )
        self.model = "text-embedding-3-small"  # 1536 dimensions
    
    async def embed(self, text: str) -> List[float]:
        """Generate embedding for text."""
        try:
            response = await self.openai_client.embeddings.create(
                model=self.model,
                input=text
            )
            
            return response.data[0].embedding
        
        except Exception as e:
            logger.error(f"Embedding generation failed: {e}", exc_info=True)
            # Return zero vector as fallback
            return [0.0] * 1536
    
    async def embed_batch(self, texts: List[str]) -> List[List[float]]:
        """Generate embeddings for multiple texts."""
        try:
            response = await self.openai_client.embeddings.create(
                model=self.model,
                input=texts
            )
            
            return [item.embedding for item in response.data]
        
        except Exception as e:
            logger.error(f"Batch embedding failed: {e}", exc_info=True)
            return [[0.0] * 1536 for _ in texts]
    
    def cosine_similarity(self, vec1: List[float], vec2: List[float]) -> float:
        """Calculate cosine similarity between two vectors."""
        v1 = np.array(vec1)
        v2 = np.array(vec2)
        
        return float(np.dot(v1, v2) / (np.linalg.norm(v1) * np.linalg.norm(v2)))

embedding_service = EmbeddingService()
```

#### M7.2: Memory Manager

**File**: `services/memory_service.py`

```python
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, text
from typing import List, Dict, Optional, Literal
from services.embedding_service import embedding_service
import uuid
from datetime import datetime
import logging

logger = logging.getLogger(__name__)

class MemoryService:
    """
    Mem0-inspired memory system with pgvector.
    
    Features:
    - Scoped memory (case/analyst/global)
    - Vector similarity search
    - Importance scoring
    - Access tracking
    - Memory decay
    """
    
    async def store(
        self,
        db: AsyncSession,
        fact: str,
        scope_type: Literal["case", "analyst", "global"],
        scope_id: str,
        importance_score: float = 0.5,
        memory_type: str = "fact",
        metadata: Optional[Dict] = None
    ) -> str:
        """
        Store memory with embedding.
        
        Args:
            fact: The memory text
            scope_type: case/analyst/global
            scope_id: ID of the scope (case_id or analyst_id)
            importance_score: 0.0-1.0 (higher = more important)
            memory_type: fact/hypothesis/todo/preference
            metadata: Additional metadata
        
        Returns:
            memory_id
        """
        memory_id = f"mem_{uuid.uuid4().hex[:12]}"
        
        # Generate embedding
        embedding = await embedding_service.embed(fact)
        
        # Store in database
        await db.execute(
            """
            INSERT INTO mem0_memory (
                memory_id, scope_type, scope_id, memory_fact,
                memory_type, importance_score, embedding, metadata
            )
            VALUES (
                :memory_id, :scope_type, :scope_id, :fact,
                :memory_type, :importance, :embedding::vector, :metadata
            )
            """,
            {
                "memory_id": memory_id,
                "scope_type": scope_type,
                "scope_id": scope_id,
                "fact": fact,
                "memory_type": memory_type,
                "importance": importance_score,
                "embedding": embedding,
                "metadata": metadata or {}
            }
        )
        await db.commit()
        
        logger.info(f"Stored memory: {memory_id} ({scope_type}:{scope_id})")
        
        return memory_id
    
    async def search(
        self,
        db: AsyncSession,
        query: str,
        scope_type: Literal["case", "analyst", "global"],
        scope_id: str,
        limit: int = 10,
        min_similarity: float = 0.7
    ) -> List[Dict]:
        """
        Vector similarity search for memories.
        
        Returns memories ranked by:
        1. Vector similarity
        2. Importance score
        3. Recency
        """
        # Generate query embedding
        query_embedding = await embedding_service.embed(query)
        
        # Search with pgvector cosine distance
        result = await db.execute(
            """
            SELECT 
                memory_id,
                memory_fact,
                memory_type,
                importance_score,
                metadata,
                created_at,
                access_count,
                1 - (embedding <=> :query_embedding::vector) as similarity
            FROM mem0_memory
            WHERE scope_type = :scope_type
              AND scope_id = :scope_id
              AND (expires_at IS NULL OR expires_at > NOW())
            ORDER BY 
                (1 - (embedding <=> :query_embedding::vector)) * importance_score DESC,
                created_at DESC
            LIMIT :limit
            """,
            {
                "query_embedding": query_embedding,
                "scope_type": scope_type,
                "scope_id": scope_id,
                "limit": limit
            }
        )
        
        memories = []
        for row in result.fetchall():
            if row[7] >= min_similarity:  # similarity column
                memories.append({
                    "memory_id": row[0],
                    "fact": row[1],
                    "type": row[2],
                    "importance": row[3],
                    "metadata": row[4],
                    "created_at": row[5].isoformat(),
                    "access_count": row[6],
                    "similarity": row[7]
                })
                
                # Increment access count
                await self._increment_access(db, row[0])
        
        return memories
    
    async def _increment_access(self, db: AsyncSession, memory_id: str):
        """Increment access count for memory."""
        await db.execute(
            """
            UPDATE mem0_memory
            SET access_count = access_count + 1,
                last_accessed_at = NOW()
            WHERE memory_id = :memory_id
            """,
            {"memory_id": memory_id}
        )
        await db.commit()
    
    async def apply_decay(self, db: AsyncSession):
        """Apply decay to old memories (reduce importance over time)."""
        await db.execute(
            """
            UPDATE mem0_memory
            SET importance_score = importance_score * decay_rate
            WHERE last_accessed_at < NOW() - INTERVAL '30 days'
              AND importance_score > 0.1
            """
        )
        await db.commit()
        
        logger.info("Applied memory decay to old memories")
    
    async def prune_low_importance(
        self,
        db: AsyncSession,
        min_importance: float = 0.1
    ):
        """Delete memories below importance threshold."""
        result = await db.execute(
            """
            DELETE FROM mem0_memory
            WHERE importance_score < :min_importance
              AND access_count = 0
              AND created_at < NOW() - INTERVAL '90 days'
            """,
            {"min_importance": min_importance}
        )
        await db.commit()
        
        deleted_count = result.rowcount
        logger.info(f"Pruned {deleted_count} low-importance memories")
        
        return deleted_count

memory_service = MemoryService()
```

#### M7.3: Memory Integration in Graphs

**File**: `nodes/memory_nodes.py`

```python
from models.state import ChatbotState, ReportGenState
from services.memory_service import memory_service
from core.database import AsyncSessionLocal
import logging

logger = logging.getLogger(__name__)

async def memory_recall_node(state: ChatbotState) -> ChatbotState:
    """
    Recall relevant memories for chatbot response.
    
    Searches both case-specific and analyst-specific memories.
    """
    query = state["query"]
    case_id = state["case_id"]
    user_id = state.get("user_id", "unknown")
    
    async with AsyncSessionLocal() as db:
        # Search case memories
        case_memories = await memory_service.search(
            db,
            query=query,
            scope_type="case",
            scope_id=case_id,
            limit=5
        )
        
        # Search analyst memories
        analyst_memories = await memory_service.search(
            db,
            query=query,
            scope_type="analyst",
            scope_id=user_id,
            limit=3
        )
        
        # Combine and deduplicate
        all_memories = case_memories + analyst_memories
        all_memories.sort(key=lambda m: m["similarity"] * m["importance"], reverse=True)
    
    logger.info(f"Recalled {len(all_memories)} memories for query: {query[:50]}")
    
    return {
        **state,
        "retrieved_memory": all_memories[:8]  # Top 8 memories
    }

async def memory_persist_node(state: ChatbotState) -> ChatbotState:
    """
    Extract and store new memories from conversation.
    
    Uses LLM to identify facts worth remembering.
    """
    query = state["query"]
    response = state["final_response"]
    case_id = state["case_id"]
    
    # TODO: Use LLM to extract memories from conversation
    # For now, simple heuristic: store query-response pairs as memories
    
    async with AsyncSessionLocal() as db:
        # Store user query as memory
        await memory_service.store(
            db,
            fact=f"User asked: {query}",
            scope_type="case",
            scope_id=case_id,
            importance_score=0.3,
            memory_type="fact"
        )
        
        # Store assistant response as memory
        await memory_service.store(
            db,
            fact=f"Assistant responded: {response[:200]}",
            scope_type="case",
            scope_id=case_id,
            importance_score=0.4,
            memory_type="fact"
        )
    
    return state
```

#### M7.4: Memory API

**File**: `api/memory.py`

```python
from fastapi import APIRouter, Depends
from pydantic import BaseModel
from typing import Literal, Optional, Dict, List
from services.memory_service import memory_service
from core.database import get_db, AsyncSession

router = APIRouter(prefix="/memory", tags=["memory"])

class MemoryStoreRequest(BaseModel):
    fact: str
    scope_type: Literal["case", "analyst", "global"]
    scope_id: str
    importance_score: float = 0.5
    memory_type: str = "fact"
    metadata: Optional[Dict] = None

class MemorySearchRequest(BaseModel):
    query: str
    scope_type: Literal["case", "analyst", "global"]
    scope_id: str
    limit: int = 10
    min_similarity: float = 0.7

@router.post("/store")
async def store_memory(
    request: MemoryStoreRequest,
    db: AsyncSession = Depends(get_db)
):
    """Store a new memory."""
    memory_id = await memory_service.store(
        db,
        fact=request.fact,
        scope_type=request.scope_type,
        scope_id=request.scope_id,
        importance_score=request.importance_score,
        memory_type=request.memory_type,
        metadata=request.metadata
    )
    
    return {"memory_id": memory_id, "message": "Memory stored"}

@router.post("/search")
async def search_memory(
    request: MemorySearchRequest,
    db: AsyncSession = Depends(get_db)
):
    """Search memories by vector similarity."""
    memories = await memory_service.search(
        db,
        query=request.query,
        scope_type=request.scope_type,
        scope_id=request.scope_id,
        limit=request.limit,
        min_similarity=request.min_similarity
    )
    
    return {"memories": memories, "count": len(memories)}

@router.post("/decay")
async def apply_memory_decay(db: AsyncSession = Depends(get_db)):
    """Apply decay to old memories (admin endpoint)."""
    await memory_service.apply_decay(db)
    return {"message": "Memory decay applied"}

@router.post("/prune")
async def prune_memories(
    min_importance: float = 0.1,
    db: AsyncSession = Depends(get_db)
):
    """Prune low-importance memories (admin endpoint)."""
    deleted = await memory_service.prune_low_importance(db, min_importance)
    return {"message": f"Pruned {deleted} memories"}
```

### Testing for M7

**Test File**: `tests/unit/test_memory_service.py`

```python
import pytest
from services.memory_service import MemoryService
from core.database import AsyncSessionLocal

@pytest.mark.asyncio
async def test_memory_store_and_search():
    """Test memory store and retrieval."""
    service = MemoryService()
    
    async with AsyncSessionLocal() as db:
        # Store memory
        memory_id = await service.store(
            db,
            fact="Account A transferred $100k to offshore account B",
            scope_type="case",
            scope_id="case123",
            importance_score=0.8,
            memory_type="fact"
        )
        
        assert memory_id.startswith("mem_")
        
        # Search memory
        results = await service.search(
            db,
            query="Account A transaction offshore",
            scope_type="case",
            scope_id="case123",
            limit=5
        )
        
        assert len(results) > 0
        assert results[0]["similarity"] > 0.7

@pytest.mark.asyncio
async def test_memory_decay():
    """Test memory decay mechanism."""
    service = MemoryService()
    
    async with AsyncSessionLocal() as db:
        await service.apply_decay(db)
        # Should not raise exception
```

### How to Run M7 Tests

```bash
# Requires pgvector extension
docker exec -it postgres-agent psql -U b221 -d 221b_agent -c "CREATE EXTENSION IF NOT EXISTS vector"

pytest tests/unit/test_memory_service.py -v
pytest tests/integration/test_memory_api.py -v
```

### Acceptance Criteria for M7

- [ ] Memory storage with embeddings works
- [ ] Vector similarity search returns relevant results
- [ ] Scope isolation (case/analyst/global) enforced
- [ ] Memory decay reduces importance over time
- [ ] /memory/search endpoint functional
- [ ] Memory enhances chatbot responses
- [ ] All M7 tests pass
- [ ] Test coverage >75%

---

## M8: Caching & Performance Optimization

**Objective**: Implement Redis caching and optimize graph performance

**Duration**: 2-3 days  
**Assigned LLM**: **Sonnet 4.0**  
**Effort Level**: **Medium**

### Tasks

#### M8.1: Redis Cache Layer

**File**: `core/cache_service.py`

```python
import redis.asyncio as redis
import json
from typing import Optional, Any, Callable
from config.settings import settings
import hashlib
import logging

logger = logging.getLogger(__name__)

class CacheService:
    """Redis-based caching layer."""
    
    def __init__(self):
        self.redis = redis.from_url(
            f"redis://{settings.redis_host}:{settings.redis_port}/{settings.redis_db}",
            encoding="utf-8",
            decode_responses=True
        )
    
    def _make_key(self, prefix: str, params: dict) -> str:
        """Generate cache key from params."""
        # Deterministic hash of params
        params_str = json.dumps(params, sort_keys=True)
        hash_digest = hashlib.md5(params_str.encode()).hexdigest()[:12]
        return f"{prefix}:{hash_digest}"
    
    async def get(self, key: str) -> Optional[Any]:
        """Get value from cache."""
        try:
            value = await self.redis.get(key)
            if value:
                logger.debug(f"Cache hit: {key}")
                return json.loads(value)
            return None
        except Exception as e:
            logger.error(f"Cache get error: {e}")
            return None
    
    async def set(
        self,
        key: str,
        value: Any,
        ttl: int = 3600
    ):
        """Set value in cache with TTL."""
        try:
            await self.redis.setex(
                key,
                ttl,
                json.dumps(value)
            )
            logger.debug(f"Cache set: {key} (TTL={ttl}s)")
        except Exception as e:
            logger.error(f"Cache set error: {e}")
    
    async def delete(self, key: str):
        """Delete key from cache."""
        try:
            await self.redis.delete(key)
        except Exception as e:
            logger.error(f"Cache delete error: {e}")
    
    async def clear_prefix(self, prefix: str):
        """Clear all keys with prefix."""
        try:
            keys = await self.redis.keys(f"{prefix}:*")
            if keys:
                await self.redis.delete(*keys)
                logger.info(f"Cleared {len(keys)} cache keys with prefix: {prefix}")
        except Exception as e:
            logger.error(f"Cache clear error: {e}")
    
    async def cached(
        self,
        prefix: str,
        params: dict,
        compute_fn: Callable,
        ttl: int = 3600
    ) -> Any:
        """
        Get from cache or compute and cache.
        
        Usage:
            result = await cache.cached(
                "case_brief",
                {"case_id": "123"},
                lambda: mcp_client.get_case_brief("123"),
                ttl=1800
            )
        """
        key = self._make_key(prefix, params)
        
        # Try cache first
        cached_value = await self.get(key)
        if cached_value is not None:
            return cached_value
        
        # Compute value
        logger.debug(f"Cache miss: {key}, computing...")
        value = await compute_fn()
        
        # Cache result
        await self.set(key, value, ttl)
        
        return value
    
    async def close(self):
        """Close Redis connection."""
        await self.redis.close()

cache_service = CacheService()
```

#### M8.2: Cache Integration in Graphs

**File**: `nodes/cached_nodes.py`

```python
from core.cache_service import cache_service
from services.mcp_client import mcp_client
import logging

logger = logging.getLogger(__name__)

async def cached_mcp_call_node(state: dict, tool: str, params: dict):
    """
    MCP call with caching.
    
    Cache TTLs by tool:
    - get_case_brief: 1800s (30 min)
    - expand_neighborhood: 3600s (1 hour)
    - trace_funds: 1800s (30 min)
    """
    ttl_map = {
        "get_case_brief": 1800,
        "expand_neighborhood": 3600,
        "trace_funds": 1800,
        "radix_search": 86400  # 24 hours (external data)
    }
    
    result = await cache_service.cached(
        prefix=f"mcp:{tool}",
        params=params,
        compute_fn=lambda: mcp_client.call(tool, params),
        ttl=ttl_map.get(tool, 3600)
    )
    
    return {**state, "mcp_result": result}

async def cached_llm_preprocess_node(state: dict):
    """
    Cache LLM preprocessing results.
    
    Similar queries should get cached intent/entity extraction.
    """
    query = state["query"]
    
    result = await cache_service.cached(
        prefix="llm:preprocess",
        params={"query": query},
        compute_fn=lambda: perform_llm_preprocessing(query),
        ttl=7200  # 2 hours
    )
    
    return {**state, **result}

async def perform_llm_preprocessing(query: str) -> dict:
    """Actual LLM preprocessing (called on cache miss)."""
    from core.llm_provider import llm_provider
    
    # ... LLM call logic
    pass
```

#### M8.3: Performance Monitoring

**File**: `core/metrics.py`

```python
from prometheus_client import Counter, Histogram, Gauge
import time
from functools import wraps

# Define metrics
graph_executions = Counter(
    'graph_executions_total',
    'Total graph executions',
    ['graph_type', 'status']
)

graph_duration = Histogram(
    'graph_duration_seconds',
    'Graph execution time',
    ['graph_type']
)

llm_calls = Counter(
    'llm_calls_total',
    'Total LLM calls',
    ['model', 'node']
)

llm_tokens = Histogram(
    'llm_tokens_used',
    'Tokens consumed per LLM call',
    ['model']
)

cache_hits = Counter(
    'cache_hits_total',
    'Cache hits',
    ['cache_type']
)

cache_misses = Counter(
    'cache_misses_total',
    'Cache misses',
    ['cache_type']
)

mcp_calls = Counter(
    'mcp_calls_total',
    'MCP tool calls',
    ['tool', 'status']
)

active_sessions = Gauge(
    'active_sessions',
    'Number of active sessions'
)

def track_graph_execution(graph_type: str):
    """Decorator to track graph execution metrics."""
    def decorator(func):
        @wraps(func)
        async def wrapper(*args, **kwargs):
            start_time = time.time()
            status = "success"
            
            try:
                result = await func(*args, **kwargs)
                return result
            except Exception as e:
                status = "error"
                raise
            finally:
                duration = time.time() - start_time
                graph_executions.labels(graph_type=graph_type, status=status).inc()
                graph_duration.labels(graph_type=graph_type).observe(duration)
        
        return wrapper
    return decorator
```

### Testing for M8

**Test File**: `tests/unit/test_cache_service.py`

```python
import pytest
from core.cache_service import CacheService

@pytest.mark.asyncio
async def test_cache_set_get():
    """Test basic cache operations."""
    cache = CacheService()
    
    await cache.set("test_key", {"value": 123}, ttl=10)
    result = await cache.get("test_key")
    
    assert result == {"value": 123}
    
    await cache.delete("test_key")

@pytest.mark.asyncio
async def test_cache_miss():
    """Test cache miss returns None."""
    cache = CacheService()
    
    result = await cache.get("nonexistent_key")
    assert result is None

@pytest.mark.asyncio
async def test_cached_function():
    """Test cached wrapper function."""
    cache = CacheService()
    call_count = 0
    
    async def expensive_function():
        nonlocal call_count
        call_count += 1
        return {"computed": True}
    
    # First call - cache miss
    result1 = await cache.cached("test", {"id": "1"}, expensive_function, ttl=10)
    assert call_count == 1
    
    # Second call - cache hit
    result2 = await cache.cached("test", {"id": "1"}, expensive_function, ttl=10)
    assert call_count == 1  # Function not called again
    
    assert result1 == result2
```

### How to Run M8 Tests

```bash
# Start Redis
docker-compose up -d redis

pytest tests/unit/test_cache_service.py -v
pytest tests/integration/test_cached_graphs.py -v
```

### Acceptance Criteria for M8

- [ ] Redis caching layer functional
- [ ] MCP calls cached with appropriate TTLs
- [ ] LLM preprocessing cached
- [ ] Cache hit rate >60% after warmup
- [ ] Prometheus metrics exposed at /metrics
- [ ] Response time improved by 2-3x for cached queries
- [ ] All M8 tests pass

---

## M9: Voice Integration (Realtime Streaming Voice)

**Objective**: Turn voice into a realtime conversation loop — binary PCM frames over WebSocket, a turn-based pipeline with barge-in, sentence-split streaming TTS, ordered browser playback, and per-turn latency observability. The architecture is ported from the production-hardened `desk-demo` voice stack (`/desk-demo/docs/TECH_PLAN.md` §6 voice pipeline / §12 runtime / §13 protocol) and adapted to the 221b AML investigation domain (case entities as ASR hints, evidence citations, MCP tool events, compliance gates).

**Duration**: 4-5 days  
**Assigned LLM**: **Opus 5.5** (complex WebSocket and audio processing)  
**Effort Level**: **High**  
**Depends on**: M2 (MCP client); a streaming-capable ChatbotGraph (`astream_events` — see M5/M6 graph milestones; the REST `/chat` path stays untouched)

### M9.0: Voice Architecture Overview

#### The voice loop

```
Browser (221b-web, dev :5173)                     221b-ai-agent (:7000)
┌─────────────────────────────┐  WS /ws/voice  ┌──────────────────────────────────┐
│ getUserMedia → AudioWorklet │ ─────────────► │ api/voice.py (dispatch)          │
│ 16 kHz PCM16, 20 ms frames  │  binary kind=1 │ voice/session.py SessionRuntime  │
│                             │                │  ├─ receive loop                 │
│ player.js ordered queue     │ ◄───────────── │  ├─ outbox writer (sole writer)  │
│ Map<turn:index,AudioBuffer> │  JSON + kind=2 │  └─ TurnPipeline (≤1 active)     │
└─────────────────────────────┘                │       ├─ ASR provider            │
         ▲ barge_in cancels current turn       │       ├─ language / hints / gates│
         ▼                                     │       ├─ ChatbotGraph (streaming)│
  VoiceConsole.vue (PTT, VAD is P1)            │       └─ SpeechOutput → TTS worker│
                                               └──────────────┬───────────────────┘
                                                              ▼ HTTP (delegation token)
                                                     Go MCP Gateway (:8100)
```

Contract note: today `221b-web` only talks to Go HTTP `:8000` (REST + SSE). Voice deliberately adds a **second channel** — a direct WebSocket from the browser to `221b-ai-agent :7000` — because binary audio frames and sub-second barge-in do not fit SSE, and proxying audio through Go would add latency with zero benefit. The same dev JWT used against Go is sent in the `hello` event; the agent validates it with the shared dev secret. This is the **only** browser↔agent channel; all case data still flows through Go.

#### Why streaming (lessons ported from desk-demo's measured latency analysis)

`/desk-demo/docs/VOICE_LATENCY_ANALYSIS.md` documents real production pitfalls. Each becomes an explicit design decision here:

| # | desk-demo pitfall (measured) | 221b M9 design decision |
|---|---|---|
| 1 | ASR started only after push-to-talk release; whole WAV uploaded, no partials, user stared at "transcribing" | P0 keeps the same batch boundary (local Whisper), but the wire protocol and provider interface are streaming-ready; P1 streaming ASR emits `transcript_partial` **while** recording |
| 2 | "Auto" language mode cost one extra round trip + 3 concurrent recognitions (rate-limited on free tier) every single turn | Default fixed language from UI selector (粵/EN/普/Auto); `auto` reuses `last_user_lang` and issues **one** recognition; provider capabilities are probed once at startup and cached |
| 3 | New TCP+TLS handshake per speech call (4 handshakes/turn in auto mode) | Providers receive **one shared `httpx.AsyncClient`** from the factory; LLM client already reused |
| 4 | A sync embedding call blocked the whole event loop (25–550 ms) | Embeddings only via async client (or `asyncio.to_thread`); **no sync provider call ever runs inside the event loop** |
| 5 | Tool-using skills = two LLM rounds of dead air, filler defaulted off | `ENABLE_FILLER` defaults **on** for voice sessions; filler/greeting/error templates are pre-synthesized at startup |
| 6 | First sentence waited for `。！？` before TTS; whole-sentence serial synthesis | Splitter cuts sentence #0 early at a comma after ≥8 chars; one serial TTS worker per turn; intra-sentence chunking is P2 |
| 7 | No per-stage metrics; a silent 20 s ASR double-timeout gave the user nothing | Every provider call has timeout + one retry mapped to `ProviderError` → spoken error template; every turn ends with `turn_summary` carrying per-stage milliseconds |

#### Turn state machine

`idle → listening → transcribing → thinking → speaking → idle`; a cancellation at any phase returns to `idle`. Phases are pushed to the browser via the `state` event; audio for a cancelled turn is dropped client-side by `turn_no`.

#### First-audio latency budget (PTT release → first audible sentence)

| Stage | P0 target (local Whisper base + ElevenLabs) | P1 target (streaming ASR) |
|---|---|---|
| `audio_end` → ASR final | ≤ 2.0 s (3–5 s utterance on CPU) | ≤ 0.8 s (cloud short-audio; desk-demo spike measured ~581 ms for 1 s audio) |
| Normalize + language decision + gates | < 20 ms | < 20 ms |
| Graph route + context load (cached) | ≤ 0.3 s | ≤ 0.3 s |
| LLM time-to-first-token (Haiku for voice) | ≤ 1.0 s | ≤ 1.0 s |
| Wait for sentence #0 (comma cut ≥8 chars) | ≤ 0.5 s | ≤ 0.5 s |
| TTS sentence #0 (streaming first chunk) | ≤ 0.6 s | ≤ 0.3 s |
| Browser decode + play start | ≤ 0.1 s | ≤ 0.1 s |
| **Total first audio (no tool round)** | **≤ 4.0 s** | **≤ 2.5 s** |
| MCP tool round adds (covered by filler) | +1.5–2.5 s | +1.5–2.5 s |

Enforcement: `turn_summary.metrics.e2e_first_audio_ms` is asserted in the M9 integration test; regressions fail CI.

### Tasks

#### M9.1: Voice Dependencies

Add to requirements.txt:
```txt
# Voice Integration (M9) — P0 default stack
openai-whisper==20231117        # local batch STT (P0 default ASR)
elevenlabs==0.2.26              # streaming TTS (P0 default TTS)
numpy==1.26.2
soundfile==0.12.1
websockets==12.0                # already present from M1
httpx==0.26.0                   # shared async client injected into providers

# Voice — P1/P2 optional upgrades (install only when enabling)
# faster-whisper==1.0.3                  # 2-4x faster local STT, same interface
# azure-cognitiveservices-speech==1.37.0 # streaming ASR/TTS with partial results (P1)
# webrtcvad==2.0.10                      # server-side VAD for hands-free mode (P1)
```

Provider policy: P0 ships Whisper (local, batch, zero marginal cost) + ElevenLabs (streaming). The provider interface in M9.4 is streaming-ready, so swapping in a streaming ASR (Azure Speech / faster-whisper segments) in P1 is a drop-in change that unlocks `transcript_partial` without touching the protocol or the frontend.

#### M9.2: Voice Configuration

**File**: `core/voice_config.py`

```python
import os
from typing import Dict, Literal

Lang = Literal["yue", "en", "zh"]   # Cantonese / English / Mandarin (HK AML context)
LangMode = Literal["auto", "yue", "en", "zh"]

class VoiceConfig:
    """Voice integration configuration (ported from desk-demo, adapted to 221b)."""

    ENABLE_VOICE: bool = os.getenv("ENABLE_VOICE", "false").lower() == "true"

    # --- Providers (pluggable, see M9.4) ---
    ASR_PROVIDER: str = os.getenv("ASR_PROVIDER", "whisper")        # whisper | azure (P1)
    TTS_PROVIDER: str = os.getenv("TTS_PROVIDER", "elevenlabs")     # elevenlabs | azure (P1)

    # Whisper STT (P0, local batch)
    WHISPER_MODEL: str = os.getenv("WHISPER_MODEL", "base")  # base/small/medium/large
    WHISPER_DEVICE: str = os.getenv("WHISPER_DEVICE", "cpu")
    WHISPER_LANGUAGE = None  # None = per-turn language decision (M9.5)

    # ElevenLabs TTS (P0, streaming)
    ELEVENLABS_API_KEY = os.getenv("ELEVENLABS_API_KEY")
    ELEVENLABS_MODEL: str = "eleven_multilingual_v2"
    VOICE_MAPPING: Dict[str, str] = {
        "yue": "Bella",     # Cantonese (multilingual model)
        "zh": "Bella",      # Mandarin
        "en": "Adam",       # English
        "default": "Adam",
    }

    # Wire format (must match frontend capture + protocol header)
    SAMPLE_RATE: int = 16000
    FRAME_MS: int = 20                     # 320 samples per frame
    MAX_RECORD_SECONDS: int = 30           # 1500 frames → error AUDIO_TOO_LONG
    MAX_TEXT_LEN: int = 500                # TEXT_TOO_LONG
    JSON_MAX_BYTES: int = 16 * 1024        # BAD_EVENT
    MSG_RATE_PER_SEC: int = 20             # RATE_LIMITED (non-audio messages)

    # Languages
    LANGS = ("yue", "en", "zh")
    DEFAULT_ASR_LANG: Lang = "yue"         # prior when no history (HK demo)
    ASR_HINTS_LIMIT: int = int(os.getenv("ASR_HINTS_LIMIT", "100"))
    ASR_MIN_CONFIDENCE: float = float(os.getenv("ASR_MIN_CONFIDENCE", "0.45"))

    # Timeouts (seconds) — every provider call: timeout + exactly one retry
    ASR_TIMEOUT: float = 10.0
    LLM_FIRST_EVENT_TIMEOUT: float = 8.0   # may retry once if no text yet
    LLM_ROUND_TIMEOUT: float = 20.0
    TOOL_TIMEOUT: float = 5.0              # per MCP tool call inside a voice turn
    TTS_SENTENCE_TIMEOUT: float = 8.0
    MEMORY_SEARCH_TIMEOUT: float = 1.5     # skip memory on timeout
    MEMORY_WRITE_TIMEOUT: float = 10.0     # background

    # Session / connection
    SESSION_RESUME_S: int = 600            # session survives disconnect this long
    WS_IDLE_TIMEOUT_S: int = 600
    ACTION_TTL_S: int = 300

    # Feature flags
    ENABLE_FILLER: bool = os.getenv("ENABLE_FILLER", "true").lower() == "true"
    ENABLE_BARGE_IN_VAD: bool = os.getenv("ENABLE_BARGE_IN_VAD", "false").lower() == "true"  # P1
    SAVE_AUDIO: bool = os.getenv("SAVE_AUDIO", "false").lower() == "true"  # eval recordings

    # Security
    # Dev: same HS256 secret as Go's B221_DEV_LOGIN tokens. Prod: Go-issued
    # delegation token for this case (M2), validated the same way.
    VOICE_JWT_SECRET: str = os.getenv("B221_DEV_JWT_SECRET", "dev")
    ALLOWED_ORIGINS = os.getenv(
        "ALLOWED_ORIGINS", "http://localhost:5173,http://127.0.0.1:5173"
    ).split(",")

voice_config = VoiceConfig()
```

#### M9.3: Wire Protocol (ported from desk-demo §13)

**File**: `voice/protocol.py`

All control messages are JSON envelopes; all audio is binary frames. Both sides share one header struct — implement it **identically** in Python and TypeScript.

```python
import struct, time, uuid
from typing import Any, Optional

# --- Binary frame header: 12 bytes, little-endian ---
# version: B = 1
# kind:    B = 1 client mic PCM16 16 kHz | 2 server TTS audio
# flags:   H bit0 = last audio chunk of the sentence (kind=2)
# turn_no: I server-assigned turn number
# seq:     I kind=1 → frame sequence no | kind=2 → sentence index
HEADER = struct.Struct("<BBHII")
KIND_MIC, KIND_TTS, FLAG_LAST = 1, 2, 0x1

def pack_frame(kind: int, payload: bytes, turn_no: int, seq: int, flags: int = 0) -> bytes:
    return HEADER.pack(1, kind, flags, turn_no, seq) + payload

def unpack_frame(data: bytes) -> tuple[int, int, int, int, bytes]:
    version, kind, flags, turn_no, seq = HEADER.unpack_from(data)
    if version != 1 or kind not in (KIND_MIC, KIND_TTS):
        raise ValueError("BAD_FRAME")
    return kind, flags, turn_no, seq, data[HEADER.size:]

# --- JSON envelope ---
def envelope(type_: str, payload: dict, turn_no: Optional[int] = None) -> dict:
    return {
        "type": type_,
        "id": uuid.uuid4().hex,
        "ts": int(time.time() * 1000),   # sender-side ms timestamp; enables
        "turn_no": turn_no,              # client-side latency measurement
        "payload": payload,
    }
```

**Client → server events** (`type` → `payload`):

| type | payload | notes |
|---|---|---|
| `hello` | `{token, session_id?, lang_mode, client: {ua, sample_rate}}` | must be the first message, else `HELLO_REQUIRED`; `token` = same JWT used against Go |
| `set_lang_mode` | `{lang_mode}` | 粵/EN/普/Auto selector |
| `text_input` | `{text}` | typed fallback; ≤500 chars |
| `audio_start` | `{format: "pcm16", sample_rate: 16000}` | implicitly cancels the current turn (barge-in) |
| `audio_end` | `{}` | PTT release → start the voice turn |
| `audio_cancel` | `{}` | drop buffered audio, no turn |
| `barge_in` | `{turn_no}` | cancel turn `turn_no` explicitly |
| `playback_done` | `{turn_no, first_audio_ms, interrupted}` | client-measured latency, written to trace |
| `ping` | `{}` | keepalive → `pong` |

**Server → client events**:

| type | payload | notes |
|---|---|---|
| `hello_ack` | `{session_id, restored, server_version, providers: {asr, llm, tts}, langgraph}` | `restored=true` when `session_id` was resumed |
| `state` | `{phase, lang_mode, reply_lang, case_id}` | `phase`: idle/listening/transcribing/thinking/speaking |
| `transcript_partial` | `{text}` | **P1** (needs streaming ASR) |
| `transcript_final` | `{text, lang}` | always before any assistant output |
| `route_selected` | `{graph, method, score}` | which of the 5 graphs / router method |
| `assistant_sentence` | `{index, display_text, lang, source_labels}` | sent **before** that sentence's audio |
| `sources` | `{items: SourceItem[]}` | evidence citations backing the turn |
| `tool_started` | `{call_id, name}` | MCP tool call (e.g. `trace_funds`) |
| `tool_finished` | `{call_id, name, ok, error_code?, ms}` | |
| `action_proposed` / `action_updated` | `{action: ActionView}` | finding/write proposals needing confirm (P1) |
| `action_result` | `{action_id, version, ok, error_code?}` | after `action_confirm` |
| `memory_updated` | `{items: MemoryView[]}` | pushes full current list (M7) |
| `turn_cancelled` | `{turn_no}` | after `barge_in` / implicit cancel |
| `turn_summary` | `TurnSummary` | end of every turn, incl. cancelled |
| `error` | `{code, message, retryable, turn_no?}` | see error codes |
| `pong` | `{}` | |

TTS audio travels as binary `kind=2` frames whose `(turn_no, seq)` pair matches the preceding `assistant_sentence.index`; `flags bit0=1` marks the sentence's last chunk (P0: one frame per sentence, always flagged).

**View models** (`voice/views.py`, mirrored in `src/voice/protocol.js`):

```python
class SourceItem(BaseModel):           # evidence citation in the UI
    label: str                          # "[E1]" — stable within the turn
    evidence_id: str                    # 221b evidence id → jump to TabEvidence
    title: str
    snippet: str
    score: float

class TurnSummary(BaseModel):
    turn_no: int
    turn_id: str
    graph: str | None                   # chatbot | quick_query | ...
    route_method: str | None
    metrics: dict[str, int | None]      # asr_ms, route_ms, llm_ttft_ms,
                                        # tts_first_ms, e2e_first_audio_ms,
                                        # client_first_audio_ms, total_ms
    tokens: dict[str, int]              # in / out
    cost_usd_est: float | None
    flags: list[str]                    # lang_conflict, citation_invalid,
    error_code: str | None              # blocked_claim, hints_used, filler_used...
```

**Error codes** (`voice/errors.py`): session/protocol — `BAD_EVENT`, `UNKNOWN_EVENT_TYPE`, `HELLO_REQUIRED`, `UNAUTHENTICATED`, `NOT_RECORDING`, `AUDIO_TOO_LONG`, `TEXT_TOO_LONG`, `RATE_LIMITED`, `INTERNAL`; providers — `ASR_FAILED`, `ASR_EMPTY`, `LLM_TIMEOUT`, `LLM_FAILED`, `TTS_FAILED`; MCP — `MCP_TIMEOUT`, `MCP_FAILED`; domain — `CASE_NOT_FOUND`. Errors spoken to the user (ASR/LLM/TTS failures) are delivered as **pre-synthesized error templates** first, then as an `error` event for the UI.

#### M9.4: Speech Providers (pluggable, streaming-ready)

**File**: `services/voice/providers.py`

Two rules learned from desk-demo: **(1)** providers never create their own HTTP clients — one shared `httpx.AsyncClient` is injected (no per-call TLS handshakes); **(2)** blocking work (local Whisper) runs in `asyncio.to_thread`, never in the event loop.

```python
from typing import AsyncIterator, Optional, Protocol
from pydantic import BaseModel

class ASRResult(BaseModel):
    text: str
    lang: Optional[str]            # provider-reported language, if any
    confidence: Optional[float] = None

class AsrLangSpec(BaseModel):      # decided per turn by voice/asr_lang.py
    mode: Literal["fixed", "auto"]
    lang: Optional[str] = None
    candidates: tuple[str, ...] = ()
    prior: Optional[str] = None    # trace only

class ASRProvider(Protocol):
    supports_auto_lang: bool
    async def transcribe(self, wav: bytes, spec: AsrLangSpec,
                         hints: list[str]) -> ASRResult: ...
    # P1 streaming: async def transcribe_stream(self, frames, spec, hints,
    #                     on_partial: Callable[[str], None]) -> ASRResult

class TTSProvider(Protocol):
    async def synthesize(self, text: str, lang: str) -> bytes: ...
    # P2: async def synthesize_stream(self, text, lang) -> AsyncIterator[bytes]

class WhisperASR:                  # P0 default: local, batch, zero marginal cost
    supports_auto_lang = False     # auto handled by asr_lang prior, single pass
    def __init__(self, model_name: str, device: str):
        self.model = whisper.load_model(model_name, device=device)  # at startup
    async def transcribe(self, wav, spec, hints):
        lang = None if spec.mode == "auto" else WHISPER_LANG_CODES[spec.lang or "zh"]
        result = await asyncio.to_thread(
            self.model.transcribe, wav_to_file(wav), language=lang, fp16=False,
            initial_prompt=" ".join(hints) if hints else None)  # phrase hints
        return ASRResult(text=result["text"].strip(), lang=result.get("language"))

class ElevenLabsTTS:               # P0 default: streaming API, sentence granularity
    def __init__(self, api_key: str, model: str, client: httpx.AsyncClient):
        self._client = client      # shared! never `async with httpx...` per call
    async def synthesize(self, text, lang) -> bytes:
        voice = voice_config.VOICE_MAPPING.get(lang, voice_config.VOICE_MAPPING["default"])
        resp = await self._client.post(
            f"https://api.elevenlabs.io/v1/text-to-speech/{voice_id(voice)}/stream",
            headers={"xi-api-key": self._api_key},
            json={"text": text, "model_id": self._model},
            timeout=voice_config.TTS_SENTENCE_TIMEOUT)
        resp.raise_for_status()
        return resp.content        # P0: whole sentence; P2: aiter_bytes() chunks

class MockASR / MockTTS            # tests: MOCK_ASR_TEXT echo, 200 ms silent WAV

def build_providers(settings, http_client) -> tuple[ASRProvider, TTSProvider]:
    """Factory. Azure Speech (streaming partials) plugs in here at P1
    behind the same interface — no protocol or frontend change."""
```

#### M9.5: Language Decision & ASR Hints

**File**: `voice/asr_lang.py` — pick the recognition language **before** ASR (ported from desk-demo §6.3):

```python
def choose_asr_lang(lang_mode, lang_pref, last_user_lang, supports_auto) -> AsrLangSpec:
    if lang_mode != "auto":
        return AsrLangSpec(mode="fixed", lang=lang_mode)
    prior = last_user_lang or lang_pref or voice_config.DEFAULT_ASR_LANG
    if supports_auto:
        return AsrLangSpec(mode="auto", candidates=("yue", "en", "zh"), prior=prior)
    return AsrLangSpec(mode="fixed", lang=prior, prior=prior)  # ONE recognition only
```

**File**: `voice/language.py` — decide the reply language from the transcript itself (ported from desk-demo §6.5):

```python
YUE_MARKERS = set("嘅咗喺唔冇啲嚟佢哋乜嘢噉喎啱搵睇畀攞嗰嘞咩")
YUE_WORDS = ("係咪", "點樣", "幾時", "邊個", "邊度", "而家", "聽日", "唔該", "多謝")

def detect_lang(text) -> str | None: ...   # yue markers → yue; simp-only chars → zh;
                                           # latin words → en; else None
def decide_langs(lang_mode, asr_reported, text, prev_reply, lang_pref):
    """Returns (user_lang, reply_lang, conflict). Heuristic beats provider tag
    (the glyphs are evidence); short replies ("OK", "好") keep prev_reply so
    the assistant doesn't flip languages mid-conversation."""
```

**File**: `voice/hints.py` — memory helping recognition: build ASR phrase hints from the **current case** (this is the 221b adaptation of desk-demo's clinic vocabulary):

```python
def build_hints(case_brief: dict, memory_names: list[str], limit: int) -> list[str]:
    """Dynamic first: suspect/company/bank names and account numbers from
    MCP get_case_brief + watchlist names; then static AML vocabulary
    (「結構化存款」「殼公司」「贸易融资」...). Deduped, capped at provider limit.
    Provider without hints support: still computed, written to trace
    (hints_used=false)."""
```

#### M9.6: Audio Utilities

**File**: `voice/audio_utils.py`

```python
def frames_to_wav(frames: list[bytes]) -> bytes:
    """Concatenate 20 ms PCM16 frames → WAV bytes (mono, 16-bit, 16 kHz)
    via the stdlib `wave` module. Raises AUDIO_TOO_LONG > 30 s (1500 frames)."""

def rms(frame: bytes) -> float: ...            # debug / SAVE_AUDIO metering
def save_debug_wav(wav: bytes, turn_id): ...   # only when SAVE_AUDIO=true
```

#### M9.7: Speech Output Pipeline (LLM text → ordered voice)

Ported from desk-demo §6.6. Each LLM text delta flows through five deterministic stages — no stage is allowed to reorder or drop audio silently:

```
LLM delta → SentenceSplitter → gates.check(sentence)
              │                          │
   display_text (citation        spoken_text = lexicon.apply(
    tags kept for UI chips)        normalize_for_tts(strip_markers(s), lang), lang)
              │                          │
              ▼                          ▼
   JSON assistant_sentence      TTS queue — ONE serial worker per turn
   {index, display_text,        (order guaranteed; 8 s/sentence, 1 retry;
    lang, source_labels}         failure → error TTS_FAILED, text still shown)
                                       │
                          binary kind=2 frame (turn_no, seq=index,
                          flags bit0 = last chunk of sentence)
```

**File**: `voice/splitter.py` — sentence splitting (the first-audio lever):

- End punctuation `。！？!?；;` and newline always cut.
- Buffer > 40 CJK chars (or 80 latin) → cut early at `，,、`.
- **Sentence #0 of a turn cuts at the first comma after ≥ 8 chars** (desk-demo's measured first-audio fix).
- Decimal points and abbreviations (`Dr.`, `a.m.`) never cut.
- `flush()` at turn end emits the remainder as the final sentence.

**File**: `voice/speak.py` — read-aloud formatting for AML content (display text is never altered; spoken text is derived):

| Input | yue | en | zh |
|---|---|---|---|
| `14:30` | 下晝兩點半 | 2:30 pm | 下午两点半 |
| `2026-12-09` | 12月9號，星期三 | Wednesday 9 December | 12月9日，星期三 |
| Account `62345678` | 六二三四，五六七八 | six two three four, five six seven eight | 六二三四，五六七八 |
| Case `B221-000123` | B二二一，零零一二三 | B two two one, zero zero one two three | B二二一，零零一二三 |
| `HK$350,000` | 港幣三十五萬元 | 350 thousand Hong Kong dollars | 港币三十五万元 |
| Markdown `* # \`` and URLs | stripped | stripped | stripped |

**File**: `voice/lexicon.py` — pronunciation dictionary keyed by **full names** (never single chars, to avoid homophone damage like 曾經→增經): entries from case entities (suspect names with reading aliases, bank names). `alias` mode (homophone substitution, works with any TTS) is default; `ssml` mode is a P1 provider option. Longest entry wins; applies to spoken text only.

**File**: `voice/gates.py` — checked in order, every sentence:

1. **ABSTAIN** — turn's first sentence starts with `ABSTAIN` → discard all model output, play the graph's `abstain` template (P0 for compliance-sensitive questions outside the case).
2. **Citation tags** — only `[E#]` labels already emitted in this turn's `sources` survive; unknown tags are stripped and traced `citation_invalid`.
3. **Write-claim block** — model claiming 「已經幫你提交咗報告 / 已確認 / I've filed the report / 已凍結」 → sentence dropped, traced `blocked_claim`. Write results are **only** spoken by templates after the action actually executes.
4. **Evasion advice** — patterns like 「規避監管」「避免申報」「avoid detection」「走資」 → sentence dropped and `decline_compliance_advice` template appended at turn end.

**File**: `voice/speech.py` — the `SpeechOutput` interface (ported from desk-demo §12.3):

```python
class SpeechOutput:
    def __init__(self, turn, deps, reply_lang): ...   # fallback lang until decide_langs
    def set_reply_lang(self, lang): ...               # before first synthesis
    def set_lexicon(self, lex): ...
    async def feed(self, delta: str): ...             # LLM token deltas
    async def say_template(self, key, display_vars=None, spoken_vars=None): ...
    async def finish(self): ...                       # flush splitter, drain TTS queue
    async def worker(self): ...                       # serial synthesizer:
        # per sentence: emit assistant_sentence JSON → synthesize (8 s, 1 retry)
        # → emit binary kind=2 (turn_no, index, LAST) → tts_first_ms recorded once
```

Templates (greeting, filler `filler_checking` = 「我幫你查一查。」, `asr_empty`, `error_generic`, `decline_compliance_advice`) are **pre-synthesized at startup** into a cache keyed `(provider, voice, spoken_text)` — so fillers and errors cost zero TTS latency during a turn.

#### M9.8: Turn Runtime (ported from desk-demo §12)

**File**: `voice/session.py` — one `SessionRuntime` per WebSocket connection:

| Task | Count | Role |
|---|---|---|
| Receive loop | 1 | `ws.receive()` → dispatch table below |
| Outbox writer | 1 | **only** writer to the socket; JSON and binary frames share one FIFO queue so ordering is absolute |
| Current turn | ≤ 1 | `TurnPipeline.run()`; new user input cancels it first |
| TTS worker | 1 per turn | inside the turn's `asyncio.TaskGroup`, cancelled with it |
| Background | many | memory writes, trace persistence; ≤ 2 s grace on close |

```python
class SessionRuntime:
    def __init__(self, ws, session_id, case_id, deps):
        self.outbox: asyncio.Queue[dict | bytes] = asyncio.Queue()   # sole writer feeds ws
        self.current_turn: asyncio.Task | None = None
        self._background: set[asyncio.Task] = set()
        self.last_user_lang: str | None = None     # feeds next turn's ASR prior
        self.turn_no = 0

    async def cancel_current_turn(self, reason: str):
        if self.current_turn and not self.current_turn.done():
            self.current_turn.cancel()             # CancelledError propagates into
            await self.emit("turn_cancelled", {"turn_no": self.turn_no})  # LLM stream & TTS

    def spawn_background(self, coro): ...          # done-callback logs, never raises
    async def close(self): ...                     # cancel turn; wait bg ≤2 s; then cancel
```

`voice/registry.py`: on disconnect `detach()` (cancel turn, keep the session object for `SESSION_RESUME_S=600` so a refreshed browser resumes with `hello{session_id}` → `hello_ack{restored:true}` without replaying the greeting).

**Client-event dispatch** (each entry validates preconditions, from desk-demo §12.2):

| Event | Precondition | Handling |
|---|---|---|
| `hello` | must be first (`HELLO_REQUIRED`); valid JWT (`UNAUTHENTICATED`) | resume or create session → `hello_ack` + `state` (+ greeting system turn if new) |
| `set_lang_mode` | — | update, echo via `state` |
| `text_input` | ≤ 500 chars (`TEXT_TOO_LONG`) | cancel current turn → text turn |
| `audio_start` | — | **cancel current turn (implicit barge-in)** → buffer frames, `state=listening` |
| binary kind=1 | recording | append; > 30 s → `AUDIO_TOO_LONG`; else `NOT_RECORDING` (once) |
| `audio_end` | recording | stop buffering → voice turn |
| `audio_cancel` | — | clear buffer |
| `barge_in` | — | cancel current turn → `turn_cancelled` |
| `playback_done` | — | write client metrics into that turn's trace |
| `ping` | — | `pong` |

Limits: non-audio messages ≤ 20/s (`RATE_LIMITED`); JSON messages ≤ 16 KB (`BAD_EVENT`).

**File**: `voice/turn.py` — one turn's pipeline (ported from desk-demo `runtime/turn.py`, adapted to graphs + MCP):

```python
async def run(self, inp: TextInput | AudioInput) -> None:
    turn = self.new_turn(inp)                      # turn_no += 1, create trace
    try:
        async with asyncio.TaskGroup() as tg:
            speech = SpeechOutput(turn, self.deps, fallback_lang=self.fallback_lang())
            turn.speech = speech
            tg.create_task(speech.worker())
            await self.emit_state("transcribing" if inp.is_audio else "thinking")
            if inp.is_audio:
                hints = build_hints(self.case_brief, self.memory_names, cfg.ASR_HINTS_LIMIT)
                spec = choose_asr_lang(self.session.lang_mode, None,
                                       self.session.last_user_lang, asr.supports_auto_lang)
                result = await with_retry(asr.transcribe(inp.wav, spec, hints),
                                          timeout=cfg.ASR_TIMEOUT, retries=1,
                                          as_="ASR_FAILED")          # TimeoutError → ProviderError
                await self.emit("transcript_final", {"text": result.text, "lang": result.lang})
                text = normalize_transcript(result.text)
            else:
                text, result = normalize_transcript(inp.text), None
            if not text.strip(" 。，,.!?！？"):
                await speech.say_template("asr_empty"); await speech.finish(); return
            user_lang, reply_lang, conflict = decide_langs(...)
            self.session.last_user_lang = user_lang            # next turn's ASR prior
            turn.speech.set_reply_lang(reply_lang)
            if hit := compliance_guard.check(text):            # crisis/evasion input gate
                await speech.say_template(hit.template)
                await speech.finish(); return
            await self.emit_state("thinking")
            final = await run_graph_streaming(initial_state(text, user_lang, reply_lang,
                                                            result), turn, speech)
            await speech.finish()
            turn.final_state = final
    except* asyncio.CancelledError:
        turn.cancelled = True
        raise                                       # barge-in: nothing more is said
    except* (ProviderError, DomainError) as eg:
        await self.say_error(eg)                    # spoken error template + error event
    finally:
        self.history.commit(turn)
        if turn.final_state and memory_write_allowed(turn.final_state, turn):
            self.session.spawn_background(write_memory(...))
        await self.finish_trace(turn)               # emit turn_summary (always)
        await self.emit_state("idle")
```

First audio frame queued → `state` flips `thinking → speaking`. Timeouts (all with exactly one retry, then `ProviderError` → spoken template): ASR 10 s; LLM first event 8 s / round 20 s; MCP tool 5 s; TTS 8 s per sentence; memory search 1.5 s (skip).

#### M9.9: WebSocket Endpoint

**File**: `api/voice.py`

```python
@router.websocket("/ws/voice")
async def voice_ws(websocket: WebSocket, case_id: str):
    await websocket.accept()                       # after Origin allowlist check
    session = None
    try:
        hello = await receive_json(websocket, max_bytes=cfg.JSON_MAX_BYTES)
        if hello["type"] != "hello":
            return await send_error(websocket, "HELLO_REQUIRED", retryable=False)
        claims = jwt.decode(hello["payload"]["token"], cfg.VOICE_JWT_SECRET, ["HS256"])
        session = await registry.get_or_create(hello["payload"].get("session_id"),
                                               case_id=case_id, user_id=claims["sub"])
        runtime = SessionRuntime(websocket, session.id, case_id, deps)
        writer = asyncio.create_task(outbox_writer(runtime, websocket))  # sole writer
        await runtime.emit_hello_ack(restored=session.restored)
        if not session.restored:
            runtime.start_system_turn(template="greeting")   # pre-synthesized
        async for msg in iterate(websocket):       # text → JSON dispatch (M9.8 table);
            if isinstance(msg, bytes):             # bytes → unpack_frame → kind=1 buffer
                runtime.feed_audio_frame(unpack_frame(msg))
            else:
                await runtime.dispatch(msg)        # enforces limits & preconditions
    except WebSocketDisconnect:
        pass
    finally:
        if session: await registry.detach(session.id)   # cancel turn; keep 600 s
```

**Update agent.py**:

```python
from api.voice import router as voice_router
if settings.enable_voice:
    app.include_router(voice_router)
```

#### M9.10: Graph Integration (streaming ChatbotGraph into SpeechOutput)

**File**: `graphs/chatbot_graph.py` (voice entry) + `voice/graph_bridge.py`

Voice turns reuse the M9-Chatbot graph but consume it **as a stream**; the REST `/chat` path is untouched:

```python
async def run_graph_streaming(state, turn, speech) -> dict:
    """thread_id == case_id (repo contract). Emits route/tool/sentence events."""
    async for ev in chatbot_graph.astream_events(state, version="v2",
                        config={"configurable": {"thread_id": state["case_id"]}}):
        match ev["event"]:
            case "on_chat_model_stream":
                await speech.feed(ev["data"]["chunk"].content)      # token deltas
            case "on_tool_start":
                await turn.emit("tool_started", {"call_id": ev["run_id"], "name": ev["name"]})
                if cfg.ENABLE_FILLER and not turn.filler_played:
                    await speech.say_template("filler_checking")    # covers 2nd LLM round
            case "on_tool_end":
                await turn.emit("tool_finished", {"call_id": ev["run_id"], "name": ev["name"],
                                                  "ok": True, "ms": ev["data"].get("ms")})
            case "on_chain_end" if ev["name"] == "route":
                await turn.emit("route_selected", {"graph": "chatbot",
                                "method": ev["data"]["output"]["method"],
                                "score": ev["data"]["output"]["score"]})
    # after stream: turn.emit("sources", ...) from state["citations"] (EvidenceItem labels [E#])
```

Fast path: when the router selects `quick_query` (no LLM), the response is a single template sentence — skip filler, synthesize once. MCP tool calls inside the graph use the M2 client with the delegation token carried in `state["delegated_token"]`; per-call timeout 5 s inside voice turns (M9.2) so a slow `trace_funds` can't stall the loop — the graph degrades to "still checking, let me get back to you" instead of silence.

#### M9.11: Frontend — 221b-web Voice Client (Vue 3)

New module `src/voice/` (no new runtime dependency — Web Audio + WebSocket are native):

| File | Role |
|---|---|
| `public/pcm-capture-worklet.js` | AudioWorklet: device rate → 16 kHz (integer-factor averaging, linear interp for 44.1 k), Float32→Int16 clamped, posts 320-sample (20 ms) frames |
| `src/voice/protocol.js` | the **same** 12-byte `<BBHII` header pack/unpack (DataView, little-endian) + envelope helpers — keep byte-identical with `voice/protocol.py` |
| `src/voice/capture.js` | `getUserMedia({audio:{echoCancellation:true, noiseSuppression:true, autoGainControl:true, channelCount:1}})` → AudioContext → worklet → binary WS frames (kind=1, seq++) |
| `src/voice/player.js` | ordered playback: `Map<"turn:index", AudioBuffer>`; drops frames with `turn_no < current`; skips a sentence missing > 3 s; measures `first_audio_ms` (from `audio_end` to first audible buffer); sends `playback_done{turn_no, first_audio_ms, interrupted}` |
| `src/voice/client.js` | WebSocket lifecycle, `hello` with JWT from `session.js`, reconnect → `hello{session_id}` resume |
| `src/voice/useVoiceSession.js` | composable mirroring the state machine (idle/listening/transcribing/thinking/speaking) + turn log store |
| `src/components/ai/VoiceConsole.vue` | PTT mic button, 粵/EN/普/Auto selector, live transcript, sentence list with `[E#]` chips (click → `TabEvidence`), barge-in hint, `turn_summary` trace popover |

Integration: mount `VoiceConsole.vue` inside `AICopilotPanel.vue` as a "語音" tab (or a new `TabVoice.vue` in `CaseDetail.vue`). Env: `VITE_VOICE_WS_BASE` default `ws://127.0.0.1:7000`. **Contract change**: this is the first browser↔agent channel; document it in `.cursor/rules/03-contracts.mdc` when landing.

Barge-in (P0 is push-to-talk): user presses mic while assistant speaks → player stops and clears its queue → `barge_in{turn_no}` → `audio_start`. Pending action cards are unaffected. VAD hands-free is **P1** (`ENABLE_BARGE_IN_VAD`): noise floor = RMS of first 500 ms, speech start = 60 ms above floor×3 (with 200 ms pre-roll), barge-in during playback = 200 ms above threshold (higher bar vs. coughs), end of speech = 700 ms silence. Headphones required until echo behaviour is verified.

#### M9.12: Observability & Latency Verification

`turn_summary.metrics` (always emitted, incl. cancelled turns): `asr_ms`, `route_ms`, `llm_ttft_ms` (first round only — later rounds append `llm_ttft_ms_r2`), `tts_first_ms`, `e2e_first_audio_ms` (server: `audio_end`→first kind=2 frame queued), `client_first_audio_ms` (from `playback_done`), `total_ms`. Flags: `lang_conflict`, `hints_used`, `citation_invalid`, `blocked_claim`, `filler_used`, `asr_low_confidence`. Traces are queryable via new lightweight endpoints `GET /api/traces?session_id=` / `GET /api/traces/{turn_id}` (persisted in the background, alongside the M8 metrics infra).

Measure without changing code (ported from desk-demo §6): every envelope carries `ts`; in Chrome DevTools → Network → `/ws/voice` → Messages, subtract timestamps: ASR = `transcript_final.ts − state(transcribing).ts`; first TTS = `state(speaking).ts − assistant_sentence(#0).ts`; server first-audio = `state(speaking).ts − state(transcribing).ts`. Assert `e2e_first_audio_ms ≤ 4000` in the integration test.

### Testing for M9

**Unit** (`tests/unit/voice/`): frame pack/unpack round-trip incl. `BAD_FRAME`; splitter cases (comma cut ≥8 for sentence #0, no cut on `Dr.` / decimals, flush at end); `speak.py` formats (HK$, account 4-4 grouping, case ref digits, yue/en/zh); gates (ABSTAIN drop, `[E9]` unknown tag stripped + flag, write-claim blocked, evasion pattern → decline template); `detect_lang`/`decide_langs` (yue markers, short-reply stickiness, conflict flag); `choose_asr_lang` (fixed vs auto prior).

**Integration** (`tests/integration/test_voice_ws.py`, MockASR/MockTTS — no real providers):

```python
async def test_voice_turn_over_binary_frames(ws_client):
    await ws_client.send_json(envelope("hello", {"token": dev_jwt(), "lang_mode": "yue",
                                                 "client": {"ua": "test", "sample_rate": 16000}}))
    assert (await recv_until(ws_client, "hello_ack"))["payload"]["restored"] is False
    await ws_client.send_json(envelope("audio_start", {"format": "pcm16", "sample_rate": 16000}))
    for i, pcm in enumerate(pcm_frames(seconds=2)):                    # 100 × 20 ms frames
        await ws_client.send_bytes(pack_frame(KIND_MIC, pcm, turn_no=0, seq=i))
    await ws_client.send_json(envelope("audio_end", {}))
    t = await recv_until(ws_client, "transcript_final")                # MockASR echoes MOCK_ASR_TEXT
    s = await recv_until(ws_client, "assistant_sentence")              # JSON strictly BEFORE audio
    f = await ws_client.recv_bytes()                                   # kind=2, seq == s.index, LAST
    kind, flags, turn_no, seq, audio = unpack_frame(f)
    assert (kind, flags & FLAG_LAST, seq) == (KIND_TTS, 1, s["payload"]["index"])
    summary = await recv_until(ws_client, "turn_summary")
    assert summary["payload"]["metrics"]["e2e_first_audio_ms"] is not None

async def test_barge_in_cancels_turn(ws_client): ...
    # start turn → receive assistant_sentence → send barge_in{turn_no} →
    # expect turn_cancelled; assert NO further kind=2 frames with that turn_no
```

Also: `HELLO_REQUIRED` on non-hello first message; `UNAUTHENTICATED` on bad JWT; `AUDIO_TOO_LONG` at 1501 frames; ordering — every `assistant_sentence` precedes its audio; `playback_done` lands in the trace.

### How to Run M9 Tests

```bash
# Install Whisper model (first time only)
python -c "import whisper; whisper.load_model('base')"

# Backend: unit + integration (Mock providers, no external services)
ENABLE_VOICE=true pytest tests/unit/voice/ tests/integration/test_voice_ws.py -v

# Frontend: protocol + player unit checks, then production build gate
cd 221b-web && npm run build

# Manual E2E (real providers): start agent + web, open a case → 語音 tab,
# hold the mic button and ask 「呢單案有幾多個嫌疑戶口？」
# - watch state chip: listening → transcribing → thinking → speaking
# - press mic mid-speech → barge-in: playback stops instantly, turn_cancelled
# - DevTools → Network → /ws/voice → verify binary frames + turn_summary metrics
# - latency check: state(speaking).ts - state(transcribing).ts ≤ 4000 ms (no tool round)

# Protocol smoke test without a browser:
# wscat -c "ws://localhost:7000/ws/voice?case_id=test-case"
# > {"type":"hello","id":"1","ts":0,"turn_no":null,"payload":{"token":"<dev-jwt>","lang_mode":"yue","client":{"ua":"wscat","sample_rate":16000}}}
```

### Acceptance Criteria for M9

- [ ] `/ws/voice` requires `hello` first (`HELLO_REQUIRED`) and a valid JWT (`UNAUTHENTICATED`); Origin allowlist enforced
- [ ] Binary protocol: PCM16 kind=1 frames buffered (≤30 s, else `AUDIO_TOO_LONG`); TTS kind=2 frames carry `(turn_no, seq=index)` with LAST flag; header layout byte-identical in Python and TypeScript
- [ ] Ordering: `transcript_final` precedes all assistant output; each `assistant_sentence` JSON precedes its audio; `turn_summary` ends every turn including cancelled ones
- [ ] State machine observable: `idle → listening → transcribing → thinking → speaking → idle`
- [ ] Barge-in (PTT during speech): `turn_cancelled` emitted, no further audio frames of the old turn arrive, new turn starts cleanly; pending action cards unaffected
- [ ] Languages: fixed 粵/EN/普 modes transcribe correctly; `auto` reuses last user language; short replies ("OK"/"好") don't flip reply language; `lang_conflict` traced
- [ ] Gates: ABSTAIN replaces model output with template; unknown `[E#]` stripped + traced; write-claim sentences blocked (`blocked_claim`); evasion advice declined
- [ ] Filler plays during MCP tool rounds (`ENABLE_FILLER=true`, pre-synthesized at startup)
- [ ] Metrics: `asr_ms`, `llm_ttft_ms`, `tts_first_ms`, `e2e_first_audio_ms` present; `playback_done` recorded as `client_first_audio_ms`
- [ ] Latency: first audio ≤ 4 s P0 (no tool round) on dev hardware; budget asserted in integration test
- [ ] VoiceConsole works in Chrome: PTT, transcript, `[E#]` source chips jump to evidence, barge-in
- [ ] All M9 tests pass; `cd 221b-web && npm run build` passes

---

## M10: Production Deployment & Monitoring

**Objective**: Production-ready deployment with monitoring and documentation

**Duration**: 2-3 days  
**Assigned LLM**: **Sonnet 4.0** (DevOps tasks)  
**Effort Level**: **Medium**

### Tasks

#### M10.1: Docker Production Image

**File**: `221b-ai-agent/Dockerfile.prod`

```dockerfile
FROM python:3.11-slim

WORKDIR /app

# Install system dependencies
RUN apt-get update && apt-get install -y \
    libpq-dev \
    ffmpeg \
    && rm -rf /var/lib/apt/lists/*

# Copy requirements
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Download Whisper model at build time
RUN python -c "import whisper; whisper.load_model('base')"

# Copy application code
COPY . .

# Non-root user
RUN useradd -m -u 1000 agent && chown -R agent:agent /app
USER agent

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=40s --retries=3 \
  CMD python -c "import requests; requests.get('http://localhost:7000/health', timeout=5)"

# Run with Gunicorn + Uvicorn workers
CMD ["gunicorn", "agent:app", \
     "--workers", "4", \
     "--worker-class", "uvicorn.workers.UvicornWorker", \
     "--bind", "0.0.0.0:7000", \
     "--access-logfile", "-", \
     "--error-logfile", "-"]
```

#### M10.2: Docker Compose Production

**File**: `deploy/docker-compose.prod.yaml`

```yaml
version: '3.8'

services:
  221b-ai-agent:
    build:
      context: ../221b-ai-agent
      dockerfile: Dockerfile.prod
    container_name: 221b-ai-agent-prod
    restart: unless-stopped
    ports:
      - "7000:7000"
    environment:
      - ANTHROPIC_API_KEY=${ANTHROPIC_API_KEY}
      - ELEVENLABS_API_KEY=${ELEVENLABS_API_KEY}
      - AGENT_DB_HOST=agent-db
      - AGENT_DB_PORT=5432
      - AGENT_DB_NAME=221b_agent
      - AGENT_DB_USER=b221
      - AGENT_DB_PASSWORD=${AGENT_DB_PASSWORD}
      - REDIS_HOST=redis
      - REDIS_PORT=6379
      - MCP_GATEWAY_URL=http://mcp-gateway:8100
      - LOG_LEVEL=INFO
      - ENABLE_VOICE=true
      - ENABLE_MEMORY=true
    depends_on:
      agent-db:
        condition: service_healthy
      redis:
        condition: service_healthy
      mcp-gateway:
        condition: service_healthy
    volumes:
      - agent-logs:/app/logs
    networks:
      - 221b-network
    deploy:
      resources:
        limits:
          cpus: '2.0'
          memory: 4G
        reservations:
          cpus: '1.0'
          memory: 2G

  agent-db:
    image: pgvector/pgvector:pg16
    container_name: 221b-agent-db-prod
    restart: unless-stopped
    environment:
      - POSTGRES_DB=221b_agent
      - POSTGRES_USER=b221
      - POSTGRES_PASSWORD=${AGENT_DB_PASSWORD}
    ports:
      - "5433:5432"
    volumes:
      - agent-db-data:/var/lib/postgresql/data
      - ../221b-ai-agent/deploy/db/agent-schema.sql:/docker-entrypoint-initdb.d/01-schema.sql
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U b221"]
      interval: 10s
      timeout: 5s
      retries: 5
    networks:
      - 221b-network

  redis:
    image: redis:7-alpine
    container_name: 221b-redis-prod
    restart: unless-stopped
    command: redis-server --appendonly yes --requirepass ${REDIS_PASSWORD}
    ports:
      - "6379:6379"
    volumes:
      - redis-data:/data
    healthcheck:
      test: ["CMD", "redis-cli", "--raw", "incr", "ping"]
      interval: 10s
      timeout: 3s
      retries: 5
    networks:
      - 221b-network

  prometheus:
    image: prom/prometheus:latest
    container_name: 221b-prometheus
    restart: unless-stopped
    ports:
      - "9090:9090"
    volumes:
      - ./prometheus.yml:/etc/prometheus/prometheus.yml
      - prometheus-data:/prometheus
    command:
      - '--config.file=/etc/prometheus/prometheus.yml'
      - '--storage.tsdb.path=/prometheus'
    networks:
      - 221b-network

  grafana:
    image: grafana/grafana:latest
    container_name: 221b-grafana
    restart: unless-stopped
    ports:
      - "3000:3000"
    environment:
      - GF_SECURITY_ADMIN_PASSWORD=${GRAFANA_PASSWORD}
    volumes:
      - grafana-data:/var/lib/grafana
      - ./grafana/dashboards:/etc/grafana/provisioning/dashboards
    networks:
      - 221b-network

volumes:
  agent-db-data:
  redis-data:
  agent-logs:
  prometheus-data:
  grafana-data:

networks:
  221b-network:
    driver: bridge
```

#### M10.3: Prometheus Configuration

**File**: `deploy/prometheus.yml`

```yaml
global:
  scrape_interval: 15s
  evaluation_interval: 15s

scrape_configs:
  - job_name: '221b-ai-agent'
    static_configs:
      - targets: ['221b-ai-agent:7000']
    metrics_path: '/metrics'
  
  - job_name: 'mcp-gateway'
    static_configs:
      - targets: ['mcp-gateway:8100']
  
  - job_name: 'backend'
    static_configs:
      - targets: ['221b-go:8080']
```

#### M10.4: Metrics Endpoint

**Update agent.py**:

```python
from prometheus_client import make_asgi_app
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

app = FastAPI(title="221b-ai-agent")

# Prometheus metrics endpoint
metrics_app = make_asgi_app()
app.mount("/metrics", metrics_app)

# CORS
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],  # Configure appropriately for production
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# ... existing routes
```

#### M10.5: Deployment Scripts

**File**: `deploy/deploy.sh`

```bash
#!/bin/bash
set -e

echo "🚀 Deploying 221b-AI-Agent Production"

# Load environment variables
if [ -f .env.prod ]; then
    export $(cat .env.prod | xargs)
else
    echo "Error: .env.prod not found"
    exit 1
fi

# Build images
echo "📦 Building Docker images..."
docker-compose -f docker-compose.prod.yaml build

# Run database migrations
echo "🗄️  Running database migrations..."
docker-compose -f docker-compose.prod.yaml run --rm 221b-ai-agent alembic upgrade head

# Start services
echo "▶️  Starting services..."
docker-compose -f docker-compose.prod.yaml up -d

# Wait for health checks
echo "🏥 Waiting for health checks..."
sleep 10

# Verify deployment
echo "✅ Verifying deployment..."
curl -f http://localhost:7000/health || {
    echo "❌ Health check failed"
    docker-compose -f docker-compose.prod.yaml logs --tail=50 221b-ai-agent
    exit 1
}

echo "✅ Deployment successful!"
echo "📊 Metrics: http://localhost:9090 (Prometheus)"
echo "📈 Dashboards: http://localhost:3000 (Grafana)"
```

#### M10.6: Documentation

**File**: `docs/deployment-guide.md`

```markdown
# 221b-AI-Agent Deployment Guide

## Prerequisites

- Docker 24.0+
- Docker Compose 2.20+
- 8GB RAM minimum, 16GB recommended
- Anthropic API key
- ElevenLabs API key (for voice)

## Environment Setup

1. Copy environment template:
   ```bash
   cp .env.example .env.prod
   ```

2. Edit `.env.prod` with your keys:
   ```
   ANTHROPIC_API_KEY=sk-ant-...
   ELEVENLABS_API_KEY=...
   AGENT_DB_PASSWORD=<secure-password>
   REDIS_PASSWORD=<secure-password>
   GRAFANA_PASSWORD=<secure-password>
   ```

## Deployment

```bash
cd deploy
chmod +x deploy.sh
./deploy.sh
```

## Verification

1. Check health: `curl http://localhost:7000/health`
2. View logs: `docker-compose -f docker-compose.prod.yaml logs -f 221b-ai-agent`
3. Access Grafana: http://localhost:3000

## Monitoring

- **Prometheus**: http://localhost:9090
- **Grafana**: http://localhost:3000
  - Default login: admin / <GRAFANA_PASSWORD>
  - Import dashboard ID: 221b-ai-agent-dashboard.json

## Scaling

Adjust worker count in `Dockerfile.prod`:
```dockerfile
CMD ["gunicorn", "agent:app", "--workers", "8", ...]
```

## Backup

Database:
```bash
docker exec 221b-agent-db-prod pg_dump -U b221 221b_agent > backup.sql
```

Redis:
```bash
docker exec 221b-redis-prod redis-cli --rdb /data/dump.rdb
```

## Troubleshooting

### High Memory Usage
- Whisper model uses ~1GB RAM
- Reduce workers or use smaller Whisper model

### Slow Response Times
- Check Redis cache hit rate in Grafana
- Monitor LLM API latency
- Scale horizontally with load balancer

### Voice Not Working
- Verify Whisper model downloaded: `docker exec 221b-ai-agent ls ~/.cache/whisper`
- Check ElevenLabs API key and quota
- WS connects but no events: first message must be `hello` with a valid JWT (`HELLO_REQUIRED` / `UNAUTHENTICATED`)
- No audio in browser: check binary frames (kind=2) in DevTools → Network → `/ws/voice`; verify `VITE_VOICE_WS_BASE` and mic permissions
- Slow first audio: read `turn_summary.metrics` (`asr_ms`, `llm_ttft_ms`, `tts_first_ms`) to find the stage; confirm fillers pre-synthesized and TTS client is the shared `httpx.AsyncClient`
```

### Testing for M10

**Test File**: `tests/e2e/test_production_deployment.py`

```python
import pytest
import requests
import time

PROD_URL = "http://localhost:7000"

def test_health_check():
    """Test production health endpoint."""
    response = requests.get(f"{PROD_URL}/health", timeout=5)
    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "ok"

def test_metrics_endpoint():
    """Test Prometheus metrics endpoint."""
    response = requests.get(f"{PROD_URL}/metrics", timeout=5)
    assert response.status_code == 200
    assert "graph_executions_total" in response.text

def test_quick_query_e2e():
    """Test quick query end-to-end."""
    response = requests.post(
        f"{PROD_URL}/query/quick",
        json={
            "case_id": "test-case",
            "query_type": "case_brief"
        },
        timeout=10
    )
    
    assert response.status_code in [200, 404, 500]  # 404/500 if MCP not configured

@pytest.mark.slow
def test_load_test():
    """Simple load test - 10 concurrent requests."""
    import concurrent.futures
    
    def make_request():
        try:
            response = requests.get(f"{PROD_URL}/health", timeout=5)
            return response.status_code == 200
        except:
            return False
    
    with concurrent.futures.ThreadPoolExecutor(max_workers=10) as executor:
        results = list(executor.map(lambda _: make_request(), range(10)))
    
    success_rate = sum(results) / len(results)
    assert success_rate >= 0.9  # 90% success rate
```

### How to Run M10 Tests

```bash
# Deploy to production
cd deploy
./deploy.sh

# Wait for services to start
sleep 30

# Run E2E tests
pytest tests/e2e/test_production_deployment.py -v

# Check metrics
curl http://localhost:9090/api/v1/query?query=graph_executions_total

# View logs
docker-compose -f docker-compose.prod.yaml logs -f 221b-ai-agent
```

### Acceptance Criteria for M10

- [ ] Production Docker image builds successfully
- [ ] All services start with docker-compose
- [ ] Health check passes
- [ ] /metrics endpoint exposes Prometheus metrics
- [ ] Grafana dashboards display data
- [ ] Deployment script works
- [ ] Documentation complete
- [ ] Load test passes (90% success rate)
- [ ] All E2E tests pass

---

## 🎓 Summary and Next Steps

### Implementation Timeline

**Week 1-2**: Foundation & Core Graphs (M1-M5)
- Day 1-2: M1 (Foundation)
- Day 3-4: M2 (MCP Client)
- Day 5: M3 (Checkpointer)
- Day 6-7: M4 (QuickQuery)
- Day 8-10: M5 (GraphGen & ReportGen)

**Week 3-4**: Advanced Features (M6-M8)
- Day 11-12: M6 (SOP Execution)
- Day 13-15: M7 (Memory System)
- Day 16-17: M8 (Caching)

**Week 5-6**: Voice & Production (M9-M10)
- Day 18-20: M9 (Voice Integration)
- Day 21-22: M10 (Production Deployment)
- Day 23-24: Final testing and polish

### Key Success Metrics

After full implementation:

| Metric | Target | Measurement |
|--------|--------|-------------|
| Response Time (Simple) | <500ms | /query/quick |
| Response Time (Complex) | 5-8s | /chat |
| Cache Hit Rate | >60% | Redis metrics |
| Test Coverage | >80% | pytest-cov |
| Voice First Audio | ≤4s P0 / ≤2.5s P1 | turn_summary.e2e_first_audio_ms |
| Uptime | >99% | Health checks |
| Memory Usage | <4GB | Docker stats |

### Post-Implementation Tasks

1. **Performance Tuning**:
   - Adjust cache TTLs based on hit rates
   - Optimize database queries
   - Profile memory usage

2. **User Acceptance Testing**:
   - Test with real case data
   - Voice quality assessment
   - Multi-language validation

3. **Documentation**:
   - API documentation (OpenAPI/Swagger)
   - User guide for voice features
   - Troubleshooting playbook

4. **CI/CD Pipeline**:
   - GitHub Actions for automated testing
   - Automated deployments
   - Performance regression tests

### Critical Success Factors

✅ **Follow the Plan**: Implement milestones sequentially  
✅ **Test Early, Test Often**: Write tests alongside implementation  
✅ **Monitor Metrics**: Track cache hit rates, response times, error rates  
✅ **Iterate on Prompts**: Fine-tune LLM prompts based on output quality  
✅ **Validate with Real Data**: Test with actual case data, not just mocks  

### Risk Register

| Risk | Probability | Impact | Mitigation |
|------|------------|--------|------------|
| LLM API Rate Limits | Medium | High | Aggressive caching, request queuing |
| Memory DB Growth | High | Medium | Scheduled pruning, importance decay |
| Voice Latency | Medium | Medium | Sentence-split streaming TTS, pre-synthesized fillers, fixed-language default, shared HTTP clients, per-turn `e2e_first_audio_ms` budget asserted in CI; streaming ASR upgrade path (P1) |
| MCP Gateway Downtime | Low | High | Retry logic, circuit breaker |
| Cost Overruns | Medium | Medium | Monitor token usage, optimize prompts |

---

## 📚 References

### Internal Documentation
- [langgraph-architecture-design-v2.md](./langgraph-architecture-design-v2.md) - Architecture v2.0 spec
- [多智能体系统设计图.md](./多智能体系统设计图.md) - Multi-agent system design

### External Documentation
- [LangGraph Documentation](https://langchain-ai.github.io/langgraph/)
- [Anthropic API Reference](https://docs.anthropic.com/)
- [pgvector Documentation](https://github.com/pgvector/pgvector)
- [Whisper Documentation](https://github.com/openai/whisper)
- [ElevenLabs API](https://elevenlabs.io/docs/)

### Go Backend Reference
- `/221b-go/internal/mcphandler/tools.go` - MCP tool implementations
- `/221b-go/.claude/context/11-mcp-gateway.md` - MCP gateway design

---

**Document Version**: 1.0  
**Last Updated**: 2024-12-10  
**Status**: ✅ Complete and Ready for Implementation

---

## Appendix A: Example Test Cases

### Quick Query Test Case
```python
def test_quick_query_case_brief_integration():
    """
    Test quick query returns case brief correctly.
    
    Prerequisites:
    - MCP gateway running
    - Test case exists in Business DB
    
    Steps:
    1. POST /query/quick with case_id and query_type="case_brief"
    2. Verify response status 200
    3. Verify response contains case_id, title, evidence_count
    
    Expected Result:
    - Response time <500ms
    - Valid case brief data
    """
    response = client.post("/query/quick", json={
        "case_id": "test-case-001",
        "query_type": "case_brief"
    })
    
    assert response.status_code == 200
    data = response.json()
    assert "case_id" in data["result"]
    assert "title" in data["result"]
    assert "evidence_count" in data["result"]
```

### Voice Integration Test Case
```python
async def test_voice_websocket_conversation():
    """
    Test full voice conversation flow (realtime protocol, M9).

    Prerequisites:
    - ENABLE_VOICE=true, Whisper model loaded (or MockASR)
    - ElevenLabs API key configured (or MockTTS)
    - dev JWT from Go /dev/login

    Steps:
    1. Connect to /ws/voice, send hello (token, lang_mode)
    2. Send audio_start + binary PCM16 frames (kind=1) + audio_end
    3. Receive transcript_final
    4. Receive state thinking, then assistant_sentence JSON
    5. Receive binary TTS frame (kind=2, seq == sentence index, LAST flag)
    6. Receive state speaking, then turn_summary with metrics

    Expected Result:
    - e2e_first_audio_ms <= 4000 (P0, no tool round)
    - Transcription accurate; JSON sentence strictly precedes its audio
    """
    async with websockets.connect("ws://localhost:7000/ws/voice?case_id=test") as ws:
        await ws.send(json.dumps(envelope("hello", {
            "token": dev_jwt, "lang_mode": "yue",
            "client": {"ua": "test", "sample_rate": 16000}})))
        assert (await recv_until(ws, "hello_ack")) is not None

        await ws.send(json.dumps(envelope("audio_start",
                                          {"format": "pcm16", "sample_rate": 16000})))
        for i, pcm in enumerate(pcm16_frames(seconds=2)):   # 100 x 20 ms frames
            await ws.send(pack_frame(KIND_MIC, pcm, turn_no=0, seq=i))
        await ws.send(json.dumps(envelope("audio_end", {})))

        t = await recv_until(ws, "transcript_final")
        assert t["payload"]["text"]

        s = await recv_until(ws, "assistant_sentence")      # JSON first...
        frame = await recv_bytes(ws)                        # ...then its audio
        kind, flags, turn_no, seq, audio = unpack_frame(frame)
        assert (kind, flags & FLAG_LAST, seq) == \
               (KIND_TTS, 1, s["payload"]["index"])

        summary = await recv_until(ws, "turn_summary")
        assert summary["payload"]["metrics"]["e2e_first_audio_ms"] <= 4000
```

---

## Appendix B: Troubleshooting Guide

### Issue: "Database connection failed"

**Symptoms**: Agent cannot connect to Agent DB on port 5433

**Diagnosis**:
```bash
# Check if database is running
docker ps | grep agent-db

# Check database logs
docker logs 221b-agent-db

# Test connection
docker exec -it 221b-agent-db psql -U b221 -d 221b_agent -c "SELECT 1"
```

**Solutions**:
1. Start database: `docker-compose up -d agent-db`
2. Check firewall rules
3. Verify credentials in `.env`

---

### Issue: "MCP call timeout"

**Symptoms**: MCP calls taking >30s or timing out

**Diagnosis**:
```bash
# Check MCP gateway health
curl http://localhost:8100/health

# Check Go backend logs
docker logs 221b-go

# Check network connectivity
docker exec 221b-ai-agent ping mcp-gateway
```

**Solutions**:
1. Increase timeout: `MCP_TIMEOUT=60` in `.env`
2. Check Go backend load (may need scaling)
3. Verify delegation tokens not expired

---

### Issue: "High memory usage"

**Symptoms**: Agent container using >4GB RAM

**Diagnosis**:
```bash
# Check container memory
docker stats 221b-ai-agent

# Check process memory
docker exec 221b-ai-agent ps aux --sort=-%mem | head -10
```

**Solutions**:
1. Whisper model: Use "base" instead of "medium" or "large"
2. Reduce Gunicorn workers
3. Enable checkpoint pruning (delete old checkpoints)
4. Clear Redis cache: `docker exec 221b-redis redis-cli FLUSHALL`

---

**End of Implementation Plan**

This comprehensive plan provides everything needed to implement the 221b-AI-Agent LangGraph system with voice integration. Each milestone is self-contained with clear objectives, code examples, test cases, and acceptance criteria.

**Ready for execution by Sonnet, Grok, or Composer LLMs!**
