"""One-shot helper around boto3 invoke_agent_runtime_command.

Wrapper used by lib/common.sh's `ac_run` because the agentcore CLI 0.18.0
one-shot mode does not reliably forward complex shell scripts as a single argv.
Reads parameters from env, streams stdout/stderr through to the host.

Env:
    AC_RUNTIME_ARN  required
    AC_REGION       default us-west-2
    AC_CMD          required — full bash one-liner
    AC_TIMEOUT      default 60
    AC_SESSION_ID   optional — pin to a specific session/VM
"""

from __future__ import annotations
import os, sys, uuid, json
import boto3
from botocore.config import Config


def _session_id() -> str:
    sid = os.environ.get("AC_SESSION_ID")
    if sid:
        # API requires >= 33 chars
        return sid if len(sid) >= 33 else (sid + "x" * (33 - len(sid)))
    return uuid.uuid4().hex + "x"  # 33 chars


def main() -> int:
    arn = os.environ["AC_RUNTIME_ARN"]
    region = os.environ.get("AC_REGION", "us-west-2")
    cmd = os.environ["AC_CMD"]
    timeout = int(os.environ.get("AC_TIMEOUT", "60"))

    # Default botocore read_timeout is 60s; long-running commands (large
    # downloads, big git clones) easily exceed that. Pin both timeouts to the
    # caller's `AC_TIMEOUT` plus generous slack so the eventstream survives
    # quiet stretches between contentDelta frames.
    cfg = Config(
        read_timeout=max(timeout + 60, 120),
        connect_timeout=20,
        retries={"max_attempts": 2, "mode": "standard"},
    )
    client = boto3.client("bedrock-agentcore", region_name=region, config=cfg)
    # The runtime's `command` field expects a full shell line; it is invoked as
    # a fresh `bash -c <line>`. We pass our script through bash explicitly so
    # the user's `cmd` may contain double quotes safely.
    import shlex

    wrapped = f"/bin/bash -c {shlex.quote(cmd)}"

    resp = client.invoke_agent_runtime_command(
        agentRuntimeArn=arn,
        runtimeSessionId=_session_id(),
        contentType="application/json",
        accept="application/vnd.amazon.eventstream",
        body={"command": wrapped, "timeout": timeout},
    )

    exit_code = None
    status = None
    for ev in resp.get("stream", []):
        chunk = ev.get("chunk", {})
        if "contentDelta" in chunk:
            d = chunk["contentDelta"]
            if d.get("stdout"):
                sys.stdout.write(d["stdout"])
                sys.stdout.flush()
            if d.get("stderr"):
                sys.stderr.write(d["stderr"])
                sys.stderr.flush()
        if "contentStop" in chunk:
            stop = chunk["contentStop"]
            exit_code = stop.get("exitCode")
            status = stop.get("status")

    if os.environ.get("AC_JSON"):
        json.dump(
            {"exitCode": exit_code, "status": status},
            sys.stderr if exit_code != 0 else sys.stdout,
        )
        print()
    return exit_code if isinstance(exit_code, int) else 1


if __name__ == "__main__":
    raise SystemExit(main())
