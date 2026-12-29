"""Transport-agnostic MCP JSON-RPC 2.0 dispatcher wrapping Lektor's RewriteService."""

from typing import Any

from pydantic import ValidationError

from lektor_gateway import __version__
from lektor_gateway.core.errors import LektorError
from lektor_gateway.domain.models import (
    FormalityLevel,
    LanguageCode,
    LanguageInfo,
    RewriteMode,
    RewriteRequest,
)
from lektor_gateway.domain.prompts import LANGUAGE_META, list_mode_info
from lektor_gateway.services.llm_client import ProviderRegistry
from lektor_gateway.services.rewriter import RewriteService

MCP_PROTOCOL_VERSION = "2024-11-05"

TOOL_DEFINITIONS: list[dict[str, Any]] = [
    {
        "name": "lektor_rewrite",
        "description": (
            "Proofread, rewrite, or explicitly translate (mode='translate' between any configured "
            "language pair, default EN <-> DE) text using Lektor's configured AI provider. "
            "Normal rewrite modes never translate."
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
                    "description": (
                        "Target/editing language "
                        "(auto, en, de, fr, es, it, nl, pt, pl, sv, tr, bn)."
                    ),
                },
                "language_pair": {
                    "type": "array",
                    "items": {
                        "type": "string",
                        "enum": [lang.value for lang in LanguageCode if lang != LanguageCode.AUTO],
                    },
                    "minItems": 2,
                    "maxItems": 2,
                    "description": (
                        "Optional [primary, secondary] language pair used when language='auto' "
                        "and mode='translate' (defaults to ['en', 'de'])."
                    ),
                },
                "formality": {
                    "type": "string",
                    "enum": [f.value for f in FormalityLevel],
                    "default": FormalityLevel.AUTO.value,
                    "description": (
                        "Register control (e.g. DE Sie/du, FR vous/tu, ES usted/tú, BN আপনি/তুমি)."
                    ),
                },
                "provider": {
                    "type": "string",
                    "description": (
                        "Optional provider (self-hosted, gemini, openai, claude, mistral, deepl)."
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
                    "maxLength": 240,
                    "description": (
                        "Optional short editing instruction (e.g. 'turn into 3 bullets')."
                    ),
                },
                "protected_terms": {
                    "type": "array",
                    "maxItems": 50,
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
    {
        "name": "lektor_list_languages",
        "description": (
            "List supported Lektor writing/translation languages with native names and "
            "per-engine capability flags (supports_deepl, deepl_supports_formality, "
            "supports_languagetool, supports_harper)."
        ),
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
        # JSON-RPC 2.0: notifications omit 'id' entirely (distinct from explicit id: null).
        if "id" not in message:
            return None
        msg_id = message.get("id")
        if not isinstance(method, str) or not method:
            return self._error(msg_id, -32600, "Invalid Request: method must be a string.")
        raw_params = message.get("params")
        if raw_params is None:
            params: dict[str, Any] = {}
        elif isinstance(raw_params, dict):
            params = raw_params
        else:
            return self._error(msg_id, -32602, "Invalid params: params must be an object.")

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
                raw_args = params.get("arguments")
                if raw_args is None:
                    args: dict[str, Any] = {}
                elif isinstance(raw_args, dict):
                    args = raw_args
                else:
                    return self._error(
                        msg_id, -32602, "Invalid params: arguments must be an object."
                    )
                return await self._call_tool(msg_id, tool_name, args)

            return self._error(msg_id, -32601, f"Method not found: {method}")
        except LektorError as exc:
            return self._error(msg_id, -32000, exc.detail)
        except ValidationError as exc:
            # Zero-PII (SEC-03): never echo raw user input_value in JSON-RPC error messages.
            fields = ", ".join(
                f"{'.'.join(str(p) for p in e.get('loc', ()))}: {e.get('msg', 'invalid')}"
                for e in exc.errors()[:3]
            )
            return self._error(msg_id, -32602, f"Invalid params ({fields})")
        except KeyError as exc:
            return self._error(msg_id, -32602, f"Missing required parameter: {exc.args[0]}")
        except (TypeError, ValueError):
            return self._error(msg_id, -32602, "Invalid parameter value or type.")
        except Exception:
            return self._error(msg_id, -32000, "Internal server error")

    async def _call_tool(
        self, msg_id: Any, name: str | None, args: dict[str, Any]
    ) -> dict[str, Any]:
        if name == "lektor_list_modes":
            modes = [m.model_dump(mode="json") for m in list_mode_info()]
            return self._tool_result(msg_id, modes)

        if name == "lektor_list_providers":
            providers = [p.model_dump(mode="json") for p in self._rewriter.list_providers()]
            return self._tool_result(msg_id, providers)

        if name == "lektor_list_languages":
            langs = [
                LanguageInfo(
                    code=meta.code,
                    name=meta.name,
                    native_name=meta.native_name or meta.name,
                    supports_deepl=bool(meta.deepl_target),
                    deepl_supports_formality=meta.deepl_supports_formality,
                    supports_languagetool=bool(meta.lt_code),
                    supports_harper=meta.supports_harper,
                ).model_dump(mode="json")
                for meta in LANGUAGE_META.values()
            ]
            return self._tool_result(msg_id, langs)

        if name == "lektor_rewrite":
            raw_pair = args.get("language_pair")
            parsed_pair: tuple[LanguageCode, LanguageCode] | None = None
            if raw_pair is not None:
                if not isinstance(raw_pair, list) or len(raw_pair) != 2:
                    raise ValueError("language_pair must be a 2-element list")
                parsed_pair = (LanguageCode(raw_pair[0]), LanguageCode(raw_pair[1]))
            raw_preserve = args.get("preserve_formatting")
            raw_explain = args.get("explain")
            req = RewriteRequest(
                text=args["text"],
                mode=RewriteMode(args.get("mode", RewriteMode.FIX_GRAMMAR.value)),
                language=LanguageCode(args.get("language", LanguageCode.AUTO.value)),
                language_pair=parsed_pair,
                formality=FormalityLevel(args.get("formality", FormalityLevel.AUTO.value)),
                provider=args.get("provider"),
                preserve_formatting=True if raw_preserve is None else raw_preserve,
                explain=False if raw_explain is None else raw_explain,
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
