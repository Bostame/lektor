from typing import Annotated

from fastapi import APIRouter, Depends

from lektor_gateway.api.deps import get_grammar_checker, verify_api_key
from lektor_gateway.domain.models import CheckRequest, CheckResponse
from lektor_gateway.services.grammar_checker import GrammarCheckService

router = APIRouter(prefix="/v1", tags=["check"], dependencies=[Depends(verify_api_key)])


@router.post("/check", response_model=CheckResponse)
async def check_grammar(
    payload: CheckRequest,
    checker: Annotated[GrammarCheckService, Depends(get_grammar_checker)],
) -> CheckResponse:
    """Run optional local offline grammar engine (LanguageTool EN+DE or Harper EN)."""
    return await checker.check(payload)
