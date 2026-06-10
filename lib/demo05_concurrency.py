"""在单个 runtime session 中并发打开 10 个 shell，再尝试第 11 个连接。

在单个 Python 进程内同时持有 10 个 WebSocket，是验证"每 runtime 10 个
shell 上限"的最直接方式。第 11 个连接预期被服务端拒绝。
"""

from __future__ import annotations
import asyncio, os, sys

from bedrock_agentcore.runtime import AgentCoreRuntimeClient


async def hold(shell, idx):
    """让 shell 保持存活，持续消费 frame 直到连接关闭。"""
    try:
        async for _ in shell:  # noqa: intentionally draining frames
            pass
    except (OSError, asyncio.CancelledError):
        pass  # shell closed or task cancelled during cleanup


async def main() -> int:
    arn = os.environ["AC_RUNTIME_ARN"]
    region = os.environ.get("AC_REGION", "us-west-2")
    session_id = os.environ["AC_SESSION_ID"]

    client = AgentCoreRuntimeClient(region=region)

    # 打开 10 个 shell
    shells = []
    holders = []
    for i in range(1, 11):
        try:
            ctx = client.open_shell(arn, session_id=session_id, shell_id=f"w{i}")
            shell = await ctx.__aenter__()
            shells.append((ctx, shell, i))
            await shell.send("echo alive\n")
            holders.append(asyncio.create_task(hold(shell, i)))
            print(f"  已打开 worker-{i}  shell_id={shell.shell_id}")
        except Exception as e:
            print(f"  worker-{i} 失败：{e!r}")
    print(f"已打开 {len(shells)} 个 shell")

    # 尝试第 11 个连接，记录拒绝信息
    print("\n尝试打开第 11 个 shell...")
    try:
        async with client.open_shell(arn, session_id=session_id, shell_id="w11") as s:
            print(f"  非预期：成功打开 shell_id={s.shell_id}")
    except Exception as e:
        print(f"  第 11 个被拒绝：{type(e).__name__}: {e}")

    # 清理
    for t in holders:
        t.cancel()
    for ctx, shell, i in shells:
        try:
            await shell.send("exit\n")
        except (OSError, asyncio.CancelledError):
            pass
        try:
            await ctx.__aexit__(None, None, None)
        except (OSError, asyncio.CancelledError):
            pass
    return 0


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))
