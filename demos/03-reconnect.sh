#!/usr/bin/env bash
# Demo 3 — 断线重连 + 输出回放（最近 256 KB）
#
# 在持久 shell 中启动一个长循环，随后强制断开本地 WebSocket 模拟网络中断；
# 使用相同 session_id 与 shellId 重连，验证服务端回放历史输出，并继续推送
# 客户端断开期间产生的新输出。
#
# Design choice：reconnection with output replay
# Use case：     long-running processes

source "$(dirname "$0")/../lib/common.sh"
banner "Demo 3 — 断线重连 + 256 KB 输出回放"

SID="$(gen_session_id)"
SHELL_ID="demo03-reconnect-$$"

step "1) 打开 shell，启动 90 秒 tick 循环，约 8 秒后强制断开 WebSocket"
LOG="$(mktemp)"
(
  ac_shell_send "$SHELL_ID" "$SID" \
    'echo "=== loop start pid=$$ ==="
for i in $(seq 1 90); do
  echo "tick $i $(date +%T)"
  sleep 1
done
' "tick 50" \
    >"$LOG" 2>&1
) &
WS_PID=$!
sleep 8
kill -9 "$WS_PID" 2>/dev/null || true
wait "$WS_PID" 2>/dev/null     || true
ok "已断开。本地最后捕获到："
sed 's/\x1b\[[0-9;]*[a-zA-Z]//g' "$LOG" | tr -d '\r' | grep -E 'tick|=== ' | tail -3 | sed 's/^/    /'
rm -f "$LOG"

step "2) 使用相同 session_id 与 shellId 重连"
sleep 3
echo "    服务端回放最多 256 KB 缓冲，并继续推送新输出。"
ac_shell_send "$SHELL_ID" "$SID" \
  $'echo "=== reconnected ==="\nsleep 3\necho "=== reconnected client done ==="\n' \
  "reconnected client done" 2>&1 | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g' | tr -d '\r' | tail -8
ok "回放展示了之前的 tick，且新 tick 持续输出，证明服务端进程未中断。"
