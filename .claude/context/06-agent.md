# 改 221b-ai-agent

当前应用是 `agent.py` 里的 FastAPI。已经存在的路由：

- `GET /health` → `{"status":"ok"}`
- `POST /query`，body `{"text":...}` → `{"result":"Received: ..."}`

`requirements.txt` 和 `pyproject.toml` 列了 `langgraph`、`langchain`、`anthropic`、`mcp`。请求路径里没有 import 它们。用户没有明确要做 M7 时，不要把这些库接进 `/query`，也不要新增 MCP client、`/runs` 或 Checkpointer。

根 README 里的 `MCP_URL` 不是本仓库配置。`.env.example` 只有：

- `ANTHROPIC_API_KEY`
- `BACKEND_URL`（默认 `http://localhost:8000`）
- `LOG_LEVEL`

测试在 `tests/`，用 FastAPI `TestClient`。不启动 Go、不连 Docker、不读真实 API key。

```bash
cd 221b-ai-agent && .venv/bin/pytest
```

`make agent` 用 `.venv/bin/uvicorn agent:app --host 0.0.0.0 --port 7000 --reload`。没有虚拟环境时只跑 `make setup-agent`，不要改成系统 Python。
