# shellcheck shell=bash
# Common helpers sourced by every demo.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ -f "${ROOT_DIR}/.env" ]]; then
  # shellcheck source=/dev/null
  source "${ROOT_DIR}/.env"
fi

: "${AWS_REGION:=us-west-2}"
: "${RUNTIME_ARN:?RUNTIME_ARN not set; run agentcore deploy first.}"
: "${RUNTIME_NAME:=AcShellDemo}"

PROJECT_DIR="${ROOT_DIR}/AcShellDemo"
PYTHON="${ROOT_DIR}/.venv/bin/python3"

if [[ ! -x "$PYTHON" ]]; then
  echo "错误：venv 不存在，请先创建：" >&2
  echo "  python3 -m venv $ROOT_DIR/.venv && $ROOT_DIR/.venv/bin/pip install boto3 bedrock-agentcore" >&2
  exit 1
fi

gen_session_id() {
  "$PYTHON" -c 'import uuid;print(uuid.uuid4().hex+"x")'
}

banner() {
  echo
  echo "════════════════════════════════════════════════════════════════"
  echo "  $*"
  echo "════════════════════════════════════════════════════════════════"
}
step() { printf '\n▶ %s\n' "$*"; }
ok()   { printf '  ✓ %s\n' "$*"; }
warn() { printf '  ! %s\n' "$*" >&2; }

# ─────────────────────────────────────────────────────────────────────────────
# ac_run <command-string> [timeout-secs]
#   One-shot exec via boto3 InvokeAgentRuntimeCommand (streams stdout/stderr).
#   Workaround for an agentcore CLI 0.18.0 quirk where `agentcore exec --json`
#   does not pass complex shell scripts as a single argv to the container.
#   Each call uses an ephemeral session-id (matches old API's stateless model).
# ─────────────────────────────────────────────────────────────────────────────
ac_run() {
  local cmd="$1" tout="${2:-60}"
  AC_RUNTIME_ARN="$RUNTIME_ARN" AC_REGION="$AWS_REGION" \
  AC_CMD="$cmd" AC_TIMEOUT="$tout" \
    "$PYTHON" "$ROOT_DIR/lib/ac_run.py"
}

# ac_run_session <session-id> <command-string> [timeout]
#   Same as ac_run, but pinned to a caller-chosen session-id so multiple calls
#   can land in the same VM (still: each call is its own bash process).
ac_run_session() {
  AC_SESSION_ID="$1" ac_run "$2" "${3:-60}"
}

# ac_shell <shell-id> [session-id]
#   Opens an interactive PTY via the agentcore CLI. Detach with Ctrl+].
#   This requires a real TTY on stdin — must be invoked from a human terminal.
ac_shell() {
  local shell_id="${1:-demo-shell}"
  if [[ -n "${2:-}" ]]; then
    agentcore exec --it --runtime "$RUNTIME_ARN" --region "$AWS_REGION" \
      --session-id "$2" --shell-id "$shell_id"
  else
    agentcore exec --it --runtime "$RUNTIME_ARN" --region "$AWS_REGION" \
      --shell-id "$shell_id"
  fi
}

# ac_shell_send <shell-id> <session-id> <script> [break-on-text]
#   Open a real WebSocket via SDK and feed <script> through stdin without
#   needing a host TTY. Used by demos that must script the persistent shell.
ac_shell_send() {
  AC_RUNTIME_ARN="$RUNTIME_ARN" AC_REGION="$AWS_REGION" \
  AC_SHELL_ID="$1" AC_SESSION_ID="$2" AC_SCRIPT="$3" \
  AC_BREAK_ON="${4:-}" \
    "$PYTHON" "$ROOT_DIR/lib/ac_shell_send.py"
}
