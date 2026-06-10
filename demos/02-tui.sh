#!/usr/bin/env bash
# Demo 2 — 在真实 PTY 上运行全屏 TUI 应用
#
# Design choice：binary framing over WebSocket（完整 TTY）

source "$(dirname "$0")/../lib/common.sh"
banner "Demo 2 — 全屏 TUI（htop / vim / less / watch）"

cat <<'TIPS'
本 demo 会进入交互式 shell。在 shell 内可依次尝试：

    htop                              # 实时图表，需要 ANSI + 光标 + 颜色
    vim /etc/os-release               # 全屏编辑器，使用 alt-screen
    less /var/log/dpkg.log            # 翻页 UI，需要光标控制
    watch -n 1 "date; uptime"         # 周期重绘，需要清屏

退出方式：
  - Ctrl+]   离开 shell 但不终止进程
  - exit     关闭 shell

对照实验 — 通过 InvokeAgentRuntimeCommand 运行同一程序：

    bash -c 'source lib/common.sh && ac_run "htop" 5'
    # 输出：Error opening terminal: unknown.
    # htop 检测到 stdout 不是 TTY、TERM 也未设置，因此拒绝启动。
    # 这说明 InvokeAgentRuntimeCommand 不向 TUI 程序提供 PTY。

按 Enter 进入交互 shell...
TIPS
read -r

ac_shell "demo02-tui"
