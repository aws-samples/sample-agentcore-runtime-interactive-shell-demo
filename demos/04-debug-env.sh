#!/usr/bin/env bash
# Demo 4 — 调试与环境检查
#
# 同一诊断任务的两种使用方式：
#   - Layer A：通过 InvokeAgentRuntimeCommand 发起脚本化探针，适合 CI 场景。
#   - Layer B：通过 InvokeAgentRuntimeCommandShell 进入交互式 shell，
#              用于现场排查。
#
# Use case：interactive debugging、environment inspection

source "$(dirname "$0")/../lib/common.sh"
banner "Demo 4 — 脚本化健康检查 vs 交互式排查"

step "Layer A — InvokeAgentRuntimeCommand：批量探针（CI 友好）"
ac_run '
  echo "── runtime 信息 ──"
  python3 --version; node --version; git --version
  echo
  echo "── 身份信息 ──"
  whoami; id; hostname
  echo
  echo "── 磁盘用量 ──"
  df -h / | tail -1
  du -sh /usr /opt /workspace 2>/dev/null | sort -h | tail -3
  echo
  echo "── 凭证链（task IAM role） ──"
  aws sts get-caller-identity --query Arn --output text 2>&1 || echo "镜像中未安装 AWS CLI"
'

step "Layer B — InvokeAgentRuntimeCommandShell：交互式 shell"
echo "  可在该 shell 中临时设置环境变量、切换目录、查看日志等。"
echo "  按 Ctrl+] 离开但不终止 shell；输入 exit 关闭 shell。"
read -p "  按 Enter 进入 shell..." -r
ac_shell "demo04-debug"
