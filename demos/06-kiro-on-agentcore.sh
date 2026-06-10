#!/usr/bin/env bash
# Demo 6 — 在 AgentCore Runtime 交互 shell 中运行 Coding Agent（Kiro CLI）
#
# 同时覆盖 InvokeAgentRuntimeCommandShell 的全部 4 项关键设计选择：
#   - Persistent state    ：Kiro 在多次命令之间保留 cwd / env / 工作区状态
#   - Binary TTY          ：Kiro REPL 依赖 ANSI 控制序列与 alt-screen 渲染
#   - Reconnect + replay  ：Ctrl+] 离开后保留 Kiro 进程及其 OAuth 会话，
#                            可使用相同 shellId 重新接入
#   - microVM isolation   ：每个 runtime session 运行在独立的 microVM 中
#
# 鉴权说明。Kiro CLI 使用 OAuth device flow（参考
# https://kiro.dev/docs/cli/authentication/）。CLI 打印 URL 与一次性 code，
# 用户在另一台设备的浏览器中完成 SSO。该流程要求 device flow 监听器在整个
# 命令序列期间保持存活，因此必须使用持久 shell。

source "$(dirname "$0")/../lib/common.sh"
banner "Demo 6 — Kiro CLI 跑在 AgentCore Runtime 的交互 shell 中"

SID="$(gen_session_id)"
SHELL_ID="kiro-main"
echo "session_id=$SID  shell_id=$SHELL_ID"

# Phase A — 通过 InvokeAgentRuntimeCommand 完成工作区准备（无 TTY）。
# kiro-cli 已预装在镜像 /home/bedrock_agentcore/.local/bin 下，本阶段仅需
# 克隆 sample repo 并验证 PATH。Phase B 会复用同一 session_id，因此
# /workspace/repo 在 Phase B 中可见。
step "Phase A — InvokeAgentRuntimeCommand：克隆 sample repo + 验证 kiro-cli"
ac_run_session "$SID" '
  set -e
  echo "── kiro-cli（已预装在镜像中） ──"
  command -v kiro-cli && kiro-cli --version
  echo
  echo "── 克隆 sample repo ──"
  rm -rf /workspace/repo
  git clone --depth 1 https://github.com/awslabs/agentcore-samples /workspace/repo
  ls /workspace/repo | head
' 240

ok "Bootstrap 完成。"

# Phase B — 通过 InvokeAgentRuntimeCommandShell 进入交互式 shell。
step "Phase B — InvokeAgentRuntimeCommandShell：在持久 PTY 中运行 Kiro"
cat <<TIPS

进入交互 shell 后依次执行（kiro-cli 已在 PATH 中）：

    cd /workspace/repo

    # 容器内无图形浏览器，必须显式选择 device flow；
    # 不加 --use-device-flow 会报 "Failed to open browser ... No such
    # file or directory"。
    kiro-cli login --use-device-flow
    # CLI 会打印一段 URL 与一次性 code。在本机浏览器打开 URL，输入 code
    # 完成 SSO，CLI 自动检测登录完成。
    kiro-cli whoami

    kiro-cli chat "扫一下这个 repo，列出每个一级目录的职责"
    kiro-cli chat --no-interactive "为 00-getting-started 写一份 5 行的 README 摘要"

退出方式：
  - Ctrl+]   离开但不终止 kiro-cli，Phase C 会重连
  - exit     关闭 shell

重连命令（已为本次会话预生成）：

    agentcore exec --it \\
      --runtime "$RUNTIME_ARN" \\
      --region  "$AWS_REGION" \\
      --session-id "$SID" \\
      --shell-id   "$SHELL_ID"

按 Enter 进入交互 shell...
TIPS
read -r

ac_shell "$SHELL_ID" "$SID"

# Phase C — 重新接入同一 shell，验证状态保留。
step "Phase C — 重连：验证 Kiro 登录态与工作目录均保留"
read -p "按 Enter 重连..." -r

ac_shell "$SHELL_ID" "$SID"
