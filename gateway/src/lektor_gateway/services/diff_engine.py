import re
from difflib import SequenceMatcher

from lektor_gateway.domain.models import DiffOp

# Tokenize into words, punctuation, and whitespace so inline diffs look natural.
_TOKEN_RE = re.compile(r"\s+|\w+|[^\w\s]", re.UNICODE)


def compute_word_diff(original: str, rewritten: str) -> list[DiffOp]:
    """Compute a clean, merged word-level diff for inline UI hints."""
    if original == rewritten:
        return [DiffOp(op="equal", text=original)] if original else []

    orig_tokens = _TOKEN_RE.findall(original)
    new_tokens = _TOKEN_RE.findall(rewritten)

    matcher = SequenceMatcher(a=orig_tokens, b=new_tokens, autojunk=False)
    ops: list[DiffOp] = []

    for tag, i1, i2, j1, j2 in matcher.get_opcodes():
        if tag == "equal":
            _append_merged(ops, "equal", "".join(orig_tokens[i1:i2]))
        elif tag == "delete":
            _append_merged(ops, "delete", "".join(orig_tokens[i1:i2]))
        elif tag == "insert":
            _append_merged(ops, "insert", "".join(new_tokens[j1:j2]))
        elif tag == "replace":
            _append_merged(ops, "delete", "".join(orig_tokens[i1:i2]))
            _append_merged(ops, "insert", "".join(new_tokens[j1:j2]))

    return ops


def _append_merged(ops: list[DiffOp], op: str, text: str) -> None:
    if not text:
        return
    if ops and ops[-1].op == op:
        ops[-1] = DiffOp(op=ops[-1].op, text=ops[-1].text + text)
    else:
        ops.append(DiffOp(op=op, text=text))  # type: ignore[arg-type]
