# Development

## Git：四个仓库，别推错 `origin`

| 目录 | `origin` 必须是 |
|------|-----------------|
| 仓库根 `221b-explore/` | `git@github.com:leixiaoxiao7/221b-explore.git` |
| `221b-go/` | `git@github.com:leixiaoxiao7/221b-go.git` |
| `221b-web/` | `git@github.com:leixiaoxiao7/221b-web.git` |
| `221b-ai-agent/` | `git@github.com:leixiaoxiao7/221b-ai-agent.git` |

根仓库的 `.gitignore` 会忽略三个代码子目录。在 Cursor 里若只打开 `221b-explore` 单文件夹，Source Control 默认跟踪的是 **workspace 仓库**，在 `221b-go` 里改代码再点 Sync，会推到 `221b-explore` 或显示「没变更」——不是 `221b-go` 推不上去，是推错了仓库。

**推荐：**

1. 用 **File → Open Workspace from File…** 打开 `221b-explore.code-workspace`（已配置嵌套仓库检测）。
2. Source Control 顶部的仓库下拉里选 **221b-go**，再 commit / push。
3. 终端里在子目录操作：`cd 221b-go && git push -u origin $(git branch --show-current)`。

核对 / 修正 remote：

```bash
chmod +x scripts/ensure-git-remotes.sh
./scripts/ensure-git-remotes.sh
```

```bash
git pull
make db-up          # optional; the Go server does not require it
make backend        # or make agent, make web
make test-backend   # or test-agent, test-web
```

`make test-web` runs `npm run build`. `221b-web/package.json` has no test script.

Go layering rules are in `221b-go/AGENTS.md`. Do not add PostgreSQL, Neo4j, Redis, or a real LLM client inside `221b-go` while that module is still on the in-memory milestones.
