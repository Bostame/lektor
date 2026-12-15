"""Transport-agnostic MCP JSON-RPC 2.0 dispatcher wrapping Lektor's RewriteService."""

from typing import Any

from lektor_gateway import __version__
from lektor_gateway.core.errors import LektorError
from lektor_gateway.domain.models import (
    FormalityLevel,
    LanguageCode,
    RewriteMode,
    RewriteRequest,
)
from lektor_gateway.domain.prompts import list_mode_info
from lektor_gateway.services.llm_client import ProviderRegistry
from lektor_gateway.services.rewriter import RewriteService

MCP_PROTOCOL_VERSION = "2024-11-05"

TOOL_DEFINITIONS: list[dict[str, Any]] = [
    {
        "name": "lektor_rewrite",
        "description": (
            "Proofread, rewrite, or explicitly translate (EN <-> DE via mode='translate') text "
            "using Lektor's configured AI provider. Normal rewrite modes never translate."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "text": {"type": "string", "description": "Original text to correct or rewrite."},
                "mode": {
                    "type": "string",
                    "enum": [m.value for m in RewriteMode],
                    "default": RewriteMode.FIX_GRAMMAR.value,
                },
                "language": {
                    "type": "string",
                    "enum": [lang.value for lang in LanguageCode],
                    "default": LanguageCode.AUTO.value,
                },
                "formality": {
                    "type": "string",
                    "enum": [f.value for f in FormalityLevel],
                    "default": FormalityLevel.AUTO.value,
                    "description": "Register control (e.g. German formal 'Sie' vs informal 'du').",
                },
                "provider": {
                    "type": "string",
                    "description": (
                        "Optional provider (self-hosted, gemini, openai, claude, mistral)."
                    ),
                },
                "preserve_formatting": {"type": "boolean", "default": True},
                "explain": {
                    "type": "boolean",
                    "default": False,
                    "description": "When true, include 1-3 brief bullets explaining key edits.",
                },
                "instruction": {
                    "type": "string",
                    "description": (
                        "Optional short editing instruction (e.g. 'turn into 3 bullets')."
                    ),
                },
                "protected_terms": {
                    "type": "array",
                    "items": {"type": "string"},
                    "description": "Optional brand/technical terms to preserve verbatim.",
                },
            },
            "required": ["text"],
        },
    },
    {
        "name": "lektor_list_modes",
        "description": "List available Lektor writing and rewrite modes.",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "lektor_list_providers",
        "description": "List configured Lektor AI providers and the active default.",
        "inputSchema": {"type": "object", "properties": {}},
    },
]


class LektorMCPServer:
    """Thin, decoupled MCP JSON-RPC 2.0 adapter sharing RewriteService & ProviderRegistry."""

    def __init__(self, rewriter: RewriteService, registry: ProviderRegistry) -> None:
        self._rewriter = rewriter
        self._registry = registry

    async def handle_message(self, message: dict[str, Any]) -> dict[str, Any] | None:
        """Process a single JSON-RPC 2.0 request. Returns None for notifications."""
        method = message.get("method")
        msg_id = message.get("id")
        params = message.get("params") or {}

        # Notifications carry no 'id' and expect no response.
        if msg_id is None:
            return None

        try:
            if method == "initialize":
                return self._ok(
                    msg_id,
                    {
                        "protocolVersion": MCP_PROTOCOL_VERSION,
                        "capabilities": {"tools": {}},
                        "serverInfo": {"name": "lektor", "version": __version__},
                    },
                )

            if method == "ping":
                return self._ok(msg_id, {})

            if method == "tools/list":
                return self._ok(msg_id, {"tools": TOOL_DEFINITIONS})

            if method == "tools/call":
                tool_name = params.get("name")
                args = params.get("arguments") or {}
                return await self._call_tool(msg_id, tool_name, args)

            return self._error(msg_id, -32601, f"Method not found: {method}")
        except LektorError as exc:
            return self._error(msg_id, -32000, exc.detail)
        except (KeyError, TypeError, ValueError) as exc:
            return self._error(msg_id, -32602, f"Invalid params: {exc}")
        except Exception:
            return self._error(msg_id, -32000, "Internal server error")

    async def _call_tool(
        self, msg_id: Any, name: str | None, args: dict[str, Any]
    ) -> dict[str, Any]:
        if name == "lektor_list_modes":
            modes = [m.model_dump(mode="json") for m in list_mode_info()]
            return self._tool_result(msg_id, modes)

        if name == "lektor_list_providers":
            providers = [p.model_dump(mode="json") for p in self._registry.list_info()]
            return self._tool_result(msg_id, providers)

        if name == "lektor_rewrite":
            req = RewriteRequest(
                text=args["text"],
                mode=RewriteMode(args.get("mode", RewriteMode.FIX_GRAMMAR.value)),
                language=LanguageCode(args.get("language", LanguageCode.AUTO.value)),
                formality=FormalityLevel(args.get("formality", FormalityLevel.AUTO.value)),
                provider=args.get("provider"),
                preserve_formatting=bool(args.get("preserve_formatting", True)),
                explain=bool(args.get("explain", False)),
                instruction=args.get("instruction"),
                protected_terms=args.get("protected_terms") or [],
            )
            res = await self._rewriter.rewrite(req)
            return self._ok(
                msg_id,
                {
                    "content": [{"type": "text", "text": res.rewritten_text}],
                    "structuredContent": res.model_dump(mode="json"),
                    "isError": False,
                },
            )

        return self._error(msg_id, -32602, f"Unknown tool: {name}")

    @staticmethod
    def _tool_result(msg_id: Any, payload: Any) -> dict[str, Any]:
        import json

        return {
            "jsonrpc": "2.0",
            "id": msg_id,
            "result": {
                "content": [{"type": "text", "text": json.dumps(payload, ensure_ascii=False)}],
                "structuredContent": {"items": payload},
                "isError": False,
            },
        }

    @staticmethod
    def _ok(msg_id: Any, result: dict[str, Any]) -> dict[str, Any]:
        return {"jsonrpc": "2.0", "id": msg_id, "result": result}

    @staticmethod
    def _error(msg_id: Any, code: int, message: str) -> dict[str, Any]:
        return {"jsonrpc": "2.0", "id": msg_id, "error": {"code": code, "message": message}}
