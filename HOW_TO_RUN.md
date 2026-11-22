# 🎮 傻瓜式启动指南

> 给不懂技术的人看的 —— 手把手教你启动整个系统

---

## 📋 前置准备（只需做一次）

### 检查你的电脑是否已安装以下软件

打开"终端"（Terminal）应用，输入以下命令检查：

```bash
# 检查 Go 是否安装
go version
# 应该看到：go version go1.26.x ...

# 检查 Node.js 是否安装
node --version
# 应该看到：v18.x.x 或更高

# 检查 npm 是否安装
npm --version
# 应该看到：9.x.x 或更高
```

**如果看到 "command not found"**，说明还没安装，需要先安装：
- Go: 访问 https://go.dev/dl/ 下载安装
- Node.js: 访问 https://nodejs.org/ 下载安装（会自动包含 npm）

---

## 🗄️ 第0步：启动数据库（只需做一次）

**位置**：打开"终端"，进入项目根目录

```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore
```

**运行**：
```bash
make dev
```

**等待 30 秒**，看到类似这样的输出就成功了：
```
✓ postgres    Started
✓ neo4j       Started  
✓ redis       Started
✓ redpanda    Started
```

**验证数据库**：
```bash
make status
```

应该看到所有服务都显示 "Up" 或 "running"。

**❗ 注意**：数据库启动后会一直运行，不需要重复执行，除非电脑重启了。

---

## 🟢 第1步：启动 Go 后端（221b-go）

### 方法A：在 GoLand IDE 中运行（推荐）

#### 1.1 打开项目

1. 启动 **GoLand**
2. 点击 **Open** 或 **打开**
3. 选择目录：`/Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-go`
4. 点击 **OK**

**等待**：第一次打开会看到 "Indexing..." 进度条，等它完成（可能需要 1-2 分钟）

#### 1.2 配置环境变量

1. 在 GoLand 顶部菜单，点击 **Run** → **Edit Configurations...**
2. 点击左上角 **+** 号 → 选择 **Go Build**
3. 填写配置：
   - **Name**: `b221 Backend`
   - **Run kind**: `File`
   - **Files**: 点击文件夹图标，选择 `cmd/b221/main.go`
   - **Working directory**: 确认是 `221b-go` 目录
   - **Environment**: 点击右边的 📂 图标，添加两行：
     ```
     B221_DEV_JWT_SECRET=dev
     B221_DEV_LOGIN=1
     ```
   - **Program arguments**: `-conf ./configs`

4. 点击 **Apply** 然后 **OK**

#### 1.3 运行后端

1. 在 GoLand 顶部，确认已选择 `b221 Backend`
2. 点击绿色的 ▶️ **Run** 按钮（或按 `Ctrl+R` / `Cmd+R`）

**看到这些说明成功**：
```
INFO msg=HTTP server started
INFO msg=gRPC server started
INFO msg=Agent door started on :8100
```

**验证后端**：打开浏览器，访问 http://127.0.0.1:8000/healthz
应该看到 "OK" 或一个绿色的 ✓

---

### 方法B：在终端中运行（不用 GoLand）

**打开新终端窗口**：

```bash
# 1. 进入 Go 后端目录
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-go

# 2. 设置环境变量（每次打开新终端都要执行）
export B221_DEV_JWT_SECRET=dev
export B221_DEV_LOGIN=1

# 3. 运行后端
go run ./cmd/b221 -conf ./configs
```

**看到类似这些说明成功**：
```
INFO msg=HTTP server started
INFO msg=gRPC server started
```

**验证**：打开浏览器，访问 http://127.0.0.1:8000/healthz

**❗ 注意**：这个终端窗口**不要关闭**，关闭了后端就停止了。

---

## 🤖 第2步：启动 Agent 模拟器（agent-sim）

### 在 GoLand 中运行

#### 2.1 添加新配置

1. 点击 **Run** → **Edit Configurations...**
2. 点击 **+** → **Go Build**
3. 填写：
   - **Name**: `agent-sim`
   - **Run kind**: `File`
   - **Files**: 选择 `cmd/agent-sim/main.go`
   - **Working directory**: 确认是 `221b-go` 目录

4. 点击 **Apply** 然后 **OK**

#### 2.2 运行 agent-sim

1. 在顶部下拉菜单选择 `agent-sim`
2. 点击绿色 ▶️ 按钮

**看到这个说明成功**：
```
Agent simulator listening on :7000
```

---

### 在终端中运行（不用 GoLand）

**打开新终端窗口**（不是运行后端的那个）：

```bash
# 1. 进入目录
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-go

# 2. 运行 agent-sim
go run ./cmd/agent-sim
```

**看到这个说明成功**：
```
Agent simulator listening on :7000
```

**❗ 注意**：这个终端窗口也**不要关闭**。

---

## 🎨 第3步：启动前端（221b-web）

### 在终端中运行

**打开新终端窗口**（第三个窗口）：

```bash
# 1. 进入前端目录
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-web

# 2. 首次运行需要安装依赖（只需做一次，5-10分钟）
npm install

# 3. 启动前端
npm run dev
```

**看到这些说明成功**：
```
  VITE v6.0.3  ready in 500 ms

  ➜  Local:   http://127.0.0.1:5173/
  ➜  Network: use --host to expose
```

**打开浏览器**：
- 自动打开了浏览器？太好了！
- 没有自动打开？手动访问 http://127.0.0.1:5173

**❗ 注意**：这个终端窗口也**不要关闭**。

---

## ✅ 验证：整个系统是否正常

### 快速测试（2分钟）

1. **浏览器中应该看到登录页面**
   - 顶部写着 "221b 调查白板"
   - 显示 "API 可达"
   - 有 4 个登录按钮

2. **点击 "Alice (analyst+mlro)" 按钮**
   - 登录成功后，顶部显示：`alice @ bank-hk-01 [analyst] [mlro]`

3. **切换到 "Ingest (ingestor)" 用户**
   - 点击顶部右侧 "切换用户"
   - 点击 "Ingest (ingestor)"
   - 应该看到一个按钮："灌一条演示告警"

4. **点击 "灌一条演示告警"**
   - 底部应该显示绿色消息："告警已灌入（请切换 analyst 刷新列表）"

5. **切换回 Alice**
   - 点击 "切换用户"
   - 选择 "Alice (analyst+mlro)"
   - **左侧列表**应该出现一个案件

6. **点击左侧的案件**
   - 中间应该显示案件详情、证据表格、图数据

7. **点击底部 "开始调查" 按钮**
   - **右侧 "Copilot / 事件流"** 应该开始显示事件
   - 看到类似：`🔧 get_case_brief`、`🔧 trace_funds` 等

**🎉 如果看到事件流，说明整个系统都跑通了！**

---

## 🔧 常见问题解决

### 问题1：端口被占用

**错误信息**：`address already in use` 或 `port 8000 already in use`

**解决方法**：
```bash
# 查看是什么占用了端口
lsof -i :8000    # 后端端口
lsof -i :7000    # agent-sim 端口
lsof -i :5173    # 前端端口

# 杀掉占用端口的进程
kill -9 <PID>    # PID 是上面命令显示的数字
```

### 问题2：数据库连不上

**检查数据库状态**：
```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore
make status
```

**如果显示 "Down" 或 "Exited"**：
```bash
make down    # 停止所有
make dev     # 重新启动
```

### 问题3：前端显示"API 不可达"

**检查后端是否运行**：
```bash
curl http://127.0.0.1:8000/healthz
```

- 如果返回 "OK" → 后端正常，刷新浏览器
- 如果报错 "connection refused" → 后端没启动，回到第1步

### 问题4：GoLand 找不到 Go SDK

1. 打开 **Preferences** (Mac: `Cmd+,` | Windows: `Ctrl+Alt+S`)
2. 搜索 "Go"
3. 点击 **GOROOT**
4. 选择 Go 安装目录（通常是 `/usr/local/go` 或 `/opt/homebrew/bin/go`）
5. 点击 **OK**

### 问题5：npm install 很慢或报错

**方法1 - 使用国内镜像**：
```bash
npm config set registry https://registry.npmmirror.com
npm install
```

**方法2 - 清理缓存重试**：
```bash
npm cache clean --force
rm -rf node_modules package-lock.json
npm install
```

---

## 📝 快速启动命令总结

**每次启动系统需要 3 个终端窗口：**

### 终端1：后端
```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-go
export B221_DEV_JWT_SECRET=dev
export B221_DEV_LOGIN=1
go run ./cmd/b221 -conf ./configs
```

### 终端2：agent-sim
```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-go
go run ./cmd/agent-sim
```

### 终端3：前端
```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore/221b-web
npm run dev
```

**然后**：浏览器打开 http://127.0.0.1:5173

---

## 🛑 如何停止系统

### 停止服务
- **GoLand**: 点击红色的 ⏹️ 按钮
- **终端**: 按 `Ctrl+C`

### 停止数据库（可选）
```bash
cd /Users/xiaoxiaoleisfatpc/Desktop/llm_demo/softwares/221b-explore
make down
```

**💡 提示**：数据库可以一直运行，不需要每次都停止。

---

## 📸 截图参考

### GoLand 运行配置应该长这样：

```
┌─────────────────────────────────────────┐
│ Name: b221 Backend                      │
│ Run kind: File                          │
│ Files: cmd/b221/main.go                 │
│ Working directory: .../221b-go          │
│ Environment:                            │
│   B221_DEV_JWT_SECRET=dev               │
│   B221_DEV_LOGIN=1                      │
│ Program arguments: -conf ./configs      │
└─────────────────────────────────────────┘
```

### 成功启动后的终端应该显示：

**后端 (终端1)**：
```
INFO msg=HTTP server started on :8000
INFO msg=gRPC server started on :9000
INFO msg=Agent door started on :8100
```

**agent-sim (终端2)**：
```
Agent simulator listening on :7000
Ready to accept investigation requests
```

**前端 (终端3)**：
```
VITE v6.0.3  ready in 500 ms
➜  Local:   http://127.0.0.1:5173/
```

---

## 🎯 完成！

现在你已经成功启动了整个 221b 调查平台！

**下一步**：
- 阅读 [START_HERE.md](START_HERE.md) 了解如何使用系统
- 阅读 [WHAT_TO_DO_NEXT.md](WHAT_TO_DO_NEXT.md) 了解开发任务

**需要帮助？**
- 查看 [INDEX.md](INDEX.md) 找到相关文档
- 检查上面的"常见问题解决"

---

**💡 小贴士**：把这三个终端窗口的标题改成 "后端"、"Agent"、"前端"，这样就不会搞混了！
