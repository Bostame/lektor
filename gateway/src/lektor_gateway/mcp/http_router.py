"""HTTP transport mounting Lektor's MCP server at POST /mcp."""

from typing import Annotated, Any

from fastapi import APIRouter, Body, Depends, Request, Response, status
from fastapi.responses import JSONResponse

from lektor_gateway.api.deps import verify_api_key
from lektor_gateway.mcp.server import LektorMCPServer

router = APIRouter(tags=["mcp"], dependencies=[Depends(verify_api_key)])


def get_mcp_server(request: Request) -> LektorMCPServer:
    return request.app.state.mcp  # type: ignore[no-any-return]


@router.post("/mcp")
async def mcp_http_endpoint(
    payload: Annotated[Any, Body()],
    mcp: Annotated[LektorMCPServer, Depends(get_mcp_server)],
) -> Response:
    """Streamable HTTP JSON-RPC 2.0 endpoint for remote MCP clients and self-hosted aggregators."""
    if not isinstance(payload, dict):
        return JSONResponse(
            content={
                "jsonrpc": "2.0",
                "id": None,
                "error": {"code": -32600, "message": "Invalid Request"},
            }
        )
    reply = await mcp.handle_message(payload)
    if reply is None:
        return Response(status_code=status.HTTP_202_ACCEPTED)
    return JSONResponse(content=reply)
