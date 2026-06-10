#!/usr/bin/env bash
# Demo 1 — 会话状态对比：InvokeAgentRuntimeCommand vs InvokeAgentRuntimeCommandShell
#
# Design choice：persistent interactive sessions
# Use case：     interactive debugging
#
# Layer A — 通过 InvokeAgentRuntimeCommand 发起两次独立调用。每次调用启动
#           一个新的 `bash -c …`，环境变量与工作目录在调用之间不保留。
# Layer B — 通过单个 InvokeAgentRuntimeCommandShell 连接执行多条命令。所有
#           输入共享一个 PTY，环境变量与工作目录跨命令保留。

source "$(dirname "$0")/../lib/common.sh"
banner "Demo 1 — InvokeAgentRuntimeCommand vs InvokeAgentRuntimeCommandShell"

step "Layer A — InvokeAgentRuntimeCommand：两次独立调用"
ac_run 'export FOO=hello-old; cd /tmp; echo "step-A FOO=$FOO cwd=$(pwd)"' || true
ac_run 'echo "step-B FOO=${FOO:-<empty>} cwd=$(pwd)"'                       || true
warn "step-B 看不到 FOO，cwd 也回到 /app：每次调用是一个新的 bash 进程。"

step "Layer B — InvokeAgentRuntimeCommandShell：单个持久 PTY"
SID="$(gen_session_id)"
ac_shell_send "demo01" "$SID" "$(cat <<'EOF'
export FOO=hello-new
cd /tmp
echo "step-A FOO=$FOO cwd=$(pwd)"
echo "step-B FOO=$FOO cwd=$(pwd)"
echo __DONE__
exit
EOF
)" "__DONE__"
ok "step-B 保留了 FOO 与 cwd：所有 stdin 由同一个 bash 进程消费。"
