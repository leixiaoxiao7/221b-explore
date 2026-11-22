# 平行测试

三条测试互不依赖，改哪个仓库跑哪条。不要为了单仓库改动把另外两个也跑一遍，除非改动了它们共用的契约。

| 命令 | 实际执行 | 需要的外部服务 |
|---|---|---|
| `make test-backend` | `cd 221b-go && go test -race ./...` | 无。不要起 compose |
| `make test-agent` | `cd 221b-ai-agent && .venv/bin/pytest` | 无。不要起 Go |
| `make test-web` | `cd 221b-web && npm run build` | 无。这不是单测 |
| `make test` | 上面三条按顺序 | 无 |

改了 `221b-go` 的行为时，子目录门禁比 `make test-backend` 更严，要带 `-count=1`：

```bash
cd 221b-go && go test -race -count=1 ./...
```

缺依赖时只补该仓库：`make setup-backend`、`make setup-agent` 或 `make setup-web`。

`make backend`、`make demo`、`make db-up` 会起 Docker。那是手动看栈，不是测试门禁。Go 单测失败时不要改去连 PostgreSQL。

跨仓库契约改动要同时看调用方和实现方，例如白板路径和 `221b-go/api/b221/v1/investigation.proto`。只改一边就算没测完。
