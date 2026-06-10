"""Send a heredoc-style script over InvokeAgentRuntimeCommandShell.

The agentcore CLI's `exec --it` refuses to attach when stdin is not a TTY,
which prevents us from feeding scripted input into a persistent shell from
a non-interactive demo. This helper opens a real WebSocket via the SDK,
streams the script as keystrokes, and prints stdout back to the terminal.

Env (all optional except AC_RUNTIME_ARN and AC_SCRIPT):
    AC_RUNTIME_ARN  required
    AC_REGION       default us-west-2
    AC_SESSION_ID   pin to a specific session
    AC_SHELL_ID     pin to a specific shell (enables reconnect)
    AC_SCRIPT       the multi-line script to feed; we append `\\nexit\\n`
    AC_BREAK_ON     optional substring; stop reading once it appears in stdout
"""

from __future__ import annotations
import asyncio, os, sys

from bedrock_agentcore.runtime import AgentCoreRuntimeClient, ShellChannel


async def main() -> int:
    arn = os.environ["AC_RUNTIME_ARN"]
    region = os.environ.get("AC_REGION", "us-west-2")
    session_id = os.environ.get("AC_SESSION_ID")
    shell_id = os.environ.get("AC_SHELL_ID")
    script = os.environ["AC_SCRIPT"]
    break_on = os.environ.get("AC_BREAK_ON")

    client = AgentCoreRuntimeClient(region=region)
    open_kwargs = {}
    if session_id:
        open_kwargs["session_id"] = session_id
    if shell_id:
        open_kwargs["shell_id"] = shell_id

    async with client.open_shell(arn, **open_kwargs) as shell:
        sys.stderr.write(
            f"[shell open: shell_id={shell.shell_id} reconnected={getattr(shell,'reconnected',False)}]\n"
        )
        await shell.send(script)
        if not script.endswith("exit\n"):
            await shell.send("\nexit\n")

        async for frame in shell:
            if frame.channel == ShellChannel.STDOUT:
                sys.stdout.write(frame.text)
                sys.stdout.flush()
                if break_on and break_on in frame.text:
                    break
            elif frame.channel == ShellChannel.STDERR:
                sys.stderr.write(frame.text)
                sys.stderr.flush()
    return 0


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))
