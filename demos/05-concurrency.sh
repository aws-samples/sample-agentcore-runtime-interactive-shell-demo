#!/usr/bin/env bash
# Demo 5 — 单 runtime session 并发 shell 上限（10 个）
#
# 在同一 Python 进程内并发打开 10 个 shell，再尝试第 11 个连接，
# 记录服务端返回的拒绝信息。
#
# Design choice：每 runtime 同时活跃 shell session 不超过 10 个。

source "$(dirname "$0")/../lib/common.sh"
banner "Demo 5 — 并发 shell 与 10 路上限"

SID="$(gen_session_id)"
echo "session_id=$SID"

AC_RUNTIME_ARN="$RUNTIME_ARN" AC_REGION="$AWS_REGION" AC_SESSION_ID="$SID" \
  "$PYTHON" "$ROOT_DIR/lib/demo05_concurrency.py"
