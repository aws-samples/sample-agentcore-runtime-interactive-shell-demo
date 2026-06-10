# AgentCore Runtime — 交互式 Shell 演示

通过 6 个递进的 Bash 演示，对比新 API `InvokeAgentRuntimeCommandShell` 与既有
`InvokeAgentRuntimeCommand` 的能力差异，并以 Kiro CLI 集成作为收尾示例，覆盖新
API 的全部关键设计选择。

参考文档：
- `InvokeAgentRuntimeCommandShell`（新）：<https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/runtime-get-started-command-shell.html>
- `InvokeAgentRuntimeCommand`：<https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/runtime-execute-command.html>
- AgentCore CLI：<https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/runtime-get-started-cli.html>
- Kiro CLI 安装：<https://kiro.dev/cli/>
- Kiro CLI 鉴权（device flow / API key）：<https://kiro.dev/docs/cli/authentication/>

---

## 1. 新旧 API 对比

| 维度 | `InvokeAgentRuntimeCommand` | `InvokeAgentRuntimeCommandShell` |
|---|---|---|
| 协议 | HTTP/2 流式（eventstream） | WebSocket 二进制帧 |
| 进程模型 | 每次调用启动一个新的 `bash -c "<cmd>"`，命令结束即退出 | 长寿命 PTY，连接内的所有输入共用同一 shell 进程 |
| 状态保留 | 命令间不保留环境变量、工作目录、命令历史 | 连接内全部保留，跨命令可见 |
| TTY / 控制序列 | 仅纯 stdout/stderr 文本 | 完整 TTY，支持 ANSI 颜色、光标控制、`htop`/`vim`/`less` 等全屏 TUI |
| 断线重连 | 不支持 | 支持，使用相同 `session_id` 与 `shellId` 重连，回放最近 256 KB 输出 |
| 并发上限 | 受 API 速率限制 | 每个 runtime 同时最多 10 个 shell，超出连接以 HTTP 429 拒绝 |
| 单次时长 | 单次调用 `timeout` ≤ 3600 秒 | 单连接 ≤ 1 小时，重连刷新计时 |
| 典型用法 | 测试、git、构建等确定性操作 | 交互式调试、长任务、AI coding agent 的执行环境 |

两个 API 作用在同一个 agent runtime 与同一个 session 上，可以混合使用。

---

## 2. 部署信息

- Region：`us-west-2`
- 账号：`<YOUR_AWS_ACCOUNT_ID>`
- CloudFormation Stack：`AgentCore-AcShellDemo-default`
- Runtime ARN：`arn:aws:bedrock-agentcore:us-west-2:<YOUR_AWS_ACCOUNT_ID>:runtime/<YOUR_RUNTIME_ID>`
- 构建方式：AWS CodeBuild（无需本地 Docker）
- 镜像内置工具：
  - 系统工具：`git curl jq ripgrep htop vim less procps node python3`
  - 已预装 Kiro CLI 2.6.0：`kiro-cli`、`kiro-cli-chat`、`kiro-cli-term`，
    位于 `/home/bedrock_agentcore/.local/bin/`，PATH 已配置。

容器通过 runtime task IAM role + SigV4 鉴权 Bedrock。该角色由 AgentCore CDK
自动生成，boto3、Strands、Kiro 都通过默认凭证链获取，镜像内不保存任何 API key。

---

## 3. 演示索引

| Demo | 脚本 | 命中的 design choice | 命中的 use case |
|---|---|---|---|
| 1 | `demos/01-state-comparison.sh` | Persistent interactive sessions | Interactive debugging |
| 2 | `demos/02-tui.sh` | Binary framing over WebSocket | Interactive debugging |
| 3 | `demos/03-reconnect.sh` | Reconnection with output replay | Long-running processes |
| 4 | `demos/04-debug-env.sh` | One-shot 与 interactive 对比 | Environment inspection |
| 5 | `demos/05-concurrency.sh` | 单 runtime 10 shell 上限（HTTP 429） | 多租户工作区 |
| 6 | `demos/06-kiro-on-agentcore.sh` | 全部 4 项设计选择 | Coding agent terminal access |

---

## 4. 在 macOS 上运行演示

建议演示顺序：1 → 5 → 3 → 4 → 2 → 6。Demo 1、3、5 完全脚本化；Demo 2、4、6
需要交互式终端。

### 4.0 前置检查

```bash
cd ~/ac-runtime-interactiveshell

# 必备文件
ls .env lib/common.sh demos/

# 包含 AgentCore SDK 的 Python venv
.venv/bin/python -c "import boto3, bedrock_agentcore.runtime; print('ok')"

# AgentCore CLI
agentcore --version          # 0.18.0

# AWS 凭证
aws sts get-caller-identity --region us-west-2
```

如 venv 缺失，重建：

```bash
python3 -m venv .venv && .venv/bin/pip install boto3 bedrock-agentcore
```

---

### 4.1 Demo 1 — 会话状态对比（约 30 秒，全自动）

```bash
bash demos/01-state-comparison.sh
```

观察要点：

- Layer A 发起两次 `InvokeAgentRuntimeCommand` 调用。step-B 输出
  `FOO=<empty>` 与 `cwd=/app`，证明状态未保留。
- Layer B 通过单个 `InvokeAgentRuntimeCommandShell` 连接执行多条命令。
  step-B 输出 `FOO=hello-new` 与 `cwd=/tmp`，证明状态在连接内保留。
- Layer B 输出中的 `[?2004h` 是 PTY 的 bracketed-paste 控制序列，
  证明该连接附带了真实终端。

---

### 4.2 Demo 5 — 并发上限（约 15 秒，全自动）

```bash
bash demos/05-concurrency.sh
```

观察要点：

- 输出 10 行 `opened worker-N`，对应 10 个并发 shell。
- 第 11 个连接被拒绝：`11th rejected: InvalidStatus: server rejected
  WebSocket connection: HTTP 429`。
- 错误信息包含 `maxShells limit exceeded for runtime session`，与文档中
  "每 runtime 10 个 shell 上限" 的说明一致。

---

### 4.3 Demo 3 — 重连与回放（约 25 秒，全自动）

```bash
bash demos/03-reconnect.sh
```

观察要点：

- 第一步启动 90 秒的 tick 循环，约 8 秒后强制关闭本地 WebSocket。脚本输出
  断开前最后捕获到的若干 tick。
- 第二步使用相同的 `session_id` 与 `shellId` 重连。回放显示历史 tick，并
  继续推送客户端断开期间产生的新 tick，证明服务端进程未中断。

---

### 4.4 Demo 4 — 调试与环境检查（半交互）

```bash
bash demos/04-debug-env.sh
# 跳过末尾的交互 shell：
bash demos/04-debug-env.sh </dev/null
```

观察要点：

- Layer A 输出 runtime fingerprint（`python3` / `node` / `git` 版本）、
  身份信息、磁盘用量、凭证链。
- Layer B 进入交互 shell，可执行临时排查操作。完成后输入 `exit` 退出。

---

### 4.5 Demo 2 — 全屏 TUI（交互式，需真终端）

```bash
bash demos/02-tui.sh
# 按 Enter 进入容器 shell。
```

进入 shell 后，分别执行以下命令：

```bash
htop                              # 按 q 退出
vim /etc/os-release               # 输入 :q 退出
less /var/log/dpkg.log            # 按 q 退出
watch -n 1 'date; uptime'         # 按 Ctrl+C 退出
tput colors && echo "256 colors"
```

退出方式：输入 `exit` 关闭 shell，或按 `Ctrl+]` 离开但不终止 shell。

对照实验（在另一个终端中通过 `InvokeAgentRuntimeCommand` 运行同样的程序）：

```bash
cd ~/ac-runtime-interactiveshell

# 1. 没有 TTY 时 htop 拒绝启动。
bash -c 'source lib/common.sh && ac_run "htop" 5'
# 预期：Error opening terminal: unknown.

# 2. less 在非 TTY 上降级为类 cat 行为。
bash -c 'source lib/common.sh && ac_run "less /etc/os-release" 5'
# 预期：直接打印文件内容，无翻页 UI。

# 3. vim 拒绝进入交互模式。
bash -c 'source lib/common.sh && ac_run "vim /etc/os-release </dev/null" 5'
# 预期：Vim: Warning: Output is not to a terminal。
```

不同 TUI 程序对"非 TTY"的反应不同（拒绝启动、降级运行、打印警告），但根因
一致：`InvokeAgentRuntimeCommand` 通过管道执行 `bash -c "<cmd>"`，没有 PTY，
也没有 `TERM` 环境变量。`InvokeAgentRuntimeCommandShell` 提供完整 PTY，
Demo 2 中的同样程序可以正常运行。

---

### 4.6 Demo 6 — Kiro CLI on AgentCore（交互式，需 Kiro 账号）

```bash
bash demos/06-kiro-on-agentcore.sh
```

Phase A 克隆一份 sample repository 并验证镜像中预装的 `kiro-cli`。Kiro CLI
已构建进镜像，运行时不再下载。

Phase B 进入交互 shell，依次执行：

```bash
cd /workspace/repo

# 容器无图形浏览器，需要显式选择 device flow；不加 --use-device-flow 会
# 报 "Failed to open browser ... No such file or directory"。
kiro-cli login --use-device-flow
# CLI 打印一段 URL 与一次性 code。在本机浏览器打开该 URL，输入 code 完成
# SSO，CLI 自动检测登录完成。

kiro-cli whoami
kiro-cli chat "扫一下这个 repo，列出每个一级目录的职责"
kiro-cli chat --no-interactive "为 00-getting-started 写一份 5 行的 README 摘要"
```

退出方式：

- `Ctrl+]`：离开但不终止 `kiro-cli`。Phase C 使用相同 `shellId` 重连，
  OAuth 会话与工作目录均保留。
- `exit`：关闭 shell。

Phase C 在按 Enter 后自动重连。重连后的 shell 内，`kiro-cli whoami` 与
`pwd` 应返回与之前相同的结果。

---

### 4.7 演示过程中常用辅助命令

```bash
# 查看 runtime 状态（agentcore CLI 子命令需要在项目目录中运行）
( cd AcShellDemo && agentcore status )

# 流式查看 runtime 日志（在另一个终端）
( cd AcShellDemo && agentcore logs )

# 在容器中执行单条命令（在仓库根目录运行）
bash -c 'source lib/common.sh && ac_run "git --version && node --version"'

# 临时打开交互 shell。按 Ctrl+] 离开。
bash -c 'source lib/common.sh && ac_shell my-test'
```

`bash demos/*.sh` 必须在仓库根目录（`ac-runtime-interactiveshell/`）下运行。
`ac_shell` 与 `ac_shell_send` 通过完整 ARN 定位 runtime，不依赖当前工作目录。

---

### 4.8 资源清理（可选）

```bash
cd ~/ac-runtime-interactiveshell/AcShellDemo
agentcore remove all
agentcore deploy -y          # 销毁已部署的 AWS 资源
```

---

## 5. Demo 6 设计说明

### 为何 Kiro CLI 必须依赖持久 shell

Kiro CLI 的主鉴权方式是 OAuth device flow：CLI 打印一段 URL 与一次性 code，
用户在浏览器完成 SSO，CLI 自动检测登录完成。

- 使用 `InvokeAgentRuntimeCommand` 时，每次调用启动新的 bash 进程，
  device flow 监听器无法跨调用存活，OAuth 状态会丢失，每次 `kiro-cli chat`
  都需要重新登录。
- 使用 `InvokeAgentRuntimeCommandShell` 时，登录后的 Kiro 会话驻留在长寿命
  bash 进程中。网络中断后使用相同 `shellId` 重连即可恢复，登录态保留。

### 两阶段编排

- Phase A（`InvokeAgentRuntimeCommand`）：克隆 sample repository 至
  `/workspace/repo`，并验证预装的 `kiro-cli`。适用于确定性、可脚本化的操作。
- Phase B（`InvokeAgentRuntimeCommandShell`）：在持久 PTY 中运行
  `kiro-cli login` 与 `kiro-cli chat`。Kiro 的 REPL、进度渲染与 device flow
  提示均依赖 TTY。

Kiro CLI 已预装在镜像 `/home/bedrock_agentcore/.local/bin/` 下，因此 demo
启动只需几秒（仅执行 git clone），无需在运行时下载约 500 MB 的二进制。
Dockerfile 中以 `bedrock_agentcore` 用户身份运行 `bash kiro-install.sh
--force`，并通过 `ENV PATH` 配置好 PATH。

### 无人值守环境的鉴权备选

在完全无人值守的环境中，可通过 SDK 环境变量或 secrets manager 注入
`KIRO_API_KEY`。本仓库默认采用 device flow，以便直观展示持久 shell 的价值。

---

## 6. 仓库结构

```
.
├── README.md
├── .env                                  # RUNTIME_ARN、AWS_REGION
├── AcShellDemo/                          # agentcore create 生成的项目骨架
│   ├── agentcore/                        # CDK 与项目配置
│   └── app/AcShellDemo/
│       ├── Dockerfile                    # 系统工具 + Kiro CLI
│       ├── main.py                       # Strands agent 占位
│       └── pyproject.toml
├── lib/
│   ├── common.sh                         # ac_run / ac_shell / ac_shell_send 等 helper
│   ├── ac_run.py                         # boto3 InvokeAgentRuntimeCommand 封装
│   ├── ac_shell_send.py                  # SDK InvokeAgentRuntimeCommandShell 封装
│   └── demo05_concurrency.py             # 并发上限验证脚本
└── demos/
    ├── 01-state-comparison.sh
    ├── 02-tui.sh
    ├── 03-reconnect.sh
    ├── 04-debug-env.sh
    ├── 05-concurrency.sh
    └── 06-kiro-on-agentcore.sh
```

---

## 7. 已知限制

- AgentCore CLI 0.18.0 在 one-shot 模式下，无法可靠地将带空格的复杂 shell
  脚本作为单一 argv 传给 `agentcore exec`。本仓库一律改用
  `boto3.invoke_agent_runtime_command`（`lib/ac_run.py`）执行 one-shot
  命令；脚本化的交互式演示改用 `AgentCoreRuntimeClient.open_shell`
  （`lib/ac_shell_send.py`）。语义与官方文档示例一致。
- `agentcore exec --it` 要求 stdin 必须是真实 TTY。脚本驱动的演示无法直接
  使用该子命令，需要走 SDK。
- 镜像中未包含 AWS CLI。如需在容器中运行 `aws sts get-caller-identity`
  之类的检查，请在 Dockerfile 的 `apt-get install` 中添加 `awscli`。

## Security

See [CONTRIBUTING](CONTRIBUTING.md#security-issue-notifications) for more information.

## License

This library is licensed under the MIT-0 License. See the LICENSE file.