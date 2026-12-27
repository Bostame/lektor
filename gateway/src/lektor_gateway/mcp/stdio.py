"""Local stdio entrypoint for MCP clients (Antigravity, Claude Desktop, Cursor).

Run with:
    python -m lektor_gateway.mcp.stdio
"""

import asyncio
import json
import sys

from lektor_gateway.config import get_settings
from lektor_gateway.mcp.server import LektorMCPServer
from lektor_gateway.services.llm_client import (
    auto_discover_self_hosted_models,
    build_provider_registry,
)
from lektor_gateway.services.rewriter import RewriteService


async def _serve_stdio() -> None:
    settings = get_settings()
    registry = build_provider_registry(settings)
    await auto_discover_self_hosted_models(settings, registry)
    rewriter = RewriteService(registry=registry, settings=settings)
    server = LektorMCPServer(rewriter=rewriter, registry=registry)

    try:
        loop = asyncio.get_running_loop()
        while True:
            line = await loop.run_in_executor(None, sys.stdin.readline)
            if not line:
                break
            line = line.strip()
            if not line:
                continue
            try:
                msg = json.loads(line)
            except json.JSONDecodeError:
                err = {
                    "jsonrpc": "2.0",
                    "id": None,
                    "error": {"code": -32700, "message": "Parse error"},
                }
                sys.stdout.write(json.dumps(err) + "\n")
                sys.stdout.flush()
                continue

            if not isinstance(msg, dict):
                err = {
                    "jsonrpc": "2.0",
                    "id": None,
                    "error": {"code": -32600, "message": "Invalid Request"},
                }
                sys.stdout.write(json.dumps(err) + "\n")
                sys.stdout.flush()
                continue

            reply = await server.handle_message(msg)
            if reply is not None:
                sys.stdout.write(json.dumps(reply, ensure_ascii=False) + "\n")
                sys.stdout.flush()
    finally:
        await rewriter.close()
        await registry.close_all()


def main() -> None:
    asyncio.run(_serve_stdio())


if __name__ == "__main__":
    main()
