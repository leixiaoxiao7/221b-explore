# 改 221b-web

Vite + Vue 3 薄客户端。依赖只有 `vue` 和 Vite。不加 Pinia、UI 库、Cytoscape、路由库或 LLM client。

浏览器只请求 Go HTTP `:8000`。新请求走 `src/api.js`；事件流走 `src/sse.js`。不要让页面调用 `:8100` 或 `:7000`。

`VITE_API_BASE` 可覆盖默认 `http://127.0.0.1:8000`。开发服务器固定 `127.0.0.1:5173`（`vite.config.js`）。

人物和租户以 `src/personas.js` 为准，与 `scripts/seed-rich-data.sh` 注入用户一一对应（analyst/mlro/external_client/supervisor 四角色 + analyst_grace 租户隔离演示 + ingest API 身份）。跨租户隔离由 RLS 保证；切换用户要清掉上一用户的列表、图和错误。

追踪表单用 RFC3339，请求体转成 protobuf 的 `seconds` / `nanos`。

`package.json` 没有 test script。验证是：

```bash
cd 221b-web && npm run build
```

不主动加 Vitest 或别的测试框架。`221b-web/README.md` 仍写 A8/A9 未做；以 `src/` 和 Go API 为准，不按那段过时说明删掉已经接上的调用。规范文件 `techs/221b调查白板前端.md` 不在这个工作区里。
