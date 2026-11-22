# Git：四个 origin

只在拥有该文件的仓库里提交。根 `.gitignore` 忽略了三个代码目录，父仓库的 Source Control 看不到它们。

| 目录 | `origin` |
|---|---|
| 本目录 | `git@github.com:leixiaoxiao7/221b-explore.git` |
| `221b-go/` | `git@github.com:leixiaoxiao7/221b-go.git` |
| `221b-web/` | `git@github.com:leixiaoxiao7/221b-web.git` |
| `221b-ai-agent/` | `git@github.com:leixiaoxiao7/221b-ai-agent.git` |

核对：`./scripts/ensure-git-remotes.sh`。

提交位置：

- 改了 `221b-go/**`：`cd 221b-go` 再 commit
- 改了 `221b-web/**`：`cd 221b-web`
- 改了 `221b-ai-agent/**`：`cd 221b-ai-agent`
- 改了 Makefile、compose、docs、infra、scripts、`.cursor`、`.claude`：留在本仓库

不要把三个代码目录 `git add` 进 `221b-explore`。不要在父仓库的 Sync 里推子仓库。

信息用 Conventional Commits，范围写清仓库：`feat(web):`、`fix(agent):`、`fix(backend):`、`docs:`。

不要提交 `.env`、`221b-ai-agent/.env`、`node_modules/`、`.venv/`、`dist/`、密钥和 `credentials.json`。`B221_DEV_JWT_SECRET=dev` 只留在本地环境，不写进新文件。

用户没有在当条消息里点名 commit、push、rebase、reset 时，不执行这些写操作。
