import re
from difflib import SequenceMatcher

from lektor_gateway.domain.models import DiffOp

# Tokenize into words, punctuation, and whitespace so inline diffs look natural.
_TOKEN_RE = re.compile(r"\s+|\w+|[^\w\s]", re.UNICODE)
# Bound worst-case O(N*M) SequenceMatcher work on large translations (mirrors Rust/Swift 250k cap).
_MAX_DIFF_CELLS = 250_000


def compute_word_diff(original: str, rewritten: str) -> list[DiffOp]:
    """Compute a clean, merged word-level diff for inline UI hints."""
    if original == rewritten:
        return [DiffOp(op="equal", text=original)] if original else []

    orig_tokens = _TOKEN_RE.findall(original)
    new_tokens = _TOKEN_RE.findall(rewritten)

    # Trim identical prefix and suffix tokens first so minor edits stay O(N).
    min_len = min(len(orig_tokens), len(new_tokens))
    prefix = 0
    while prefix < min_len and orig_tokens[prefix] == new_tokens[prefix]:
        prefix += 1

    suffix = 0
    max_suffix = min_len - prefix
    while (
        suffix < max_suffix
        and orig_tokens[len(orig_tokens) - 1 - suffix] == new_tokens[len(new_tokens) - 1 - suffix]
    ):
        suffix += 1

    ops: list[DiffOp] = []
    if prefix > 0:
        _append_merged(ops, "equal", "".join(orig_tokens[:prefix]))

    mid_orig = orig_tokens[prefix : len(orig_tokens) - suffix]
    mid_new = new_tokens[prefix : len(new_tokens) - suffix]

    if len(mid_orig) * len(mid_new) > _MAX_DIFF_CELLS:
        if mid_orig:
            _append_merged(ops, "delete", "".join(mid_orig))
        if mid_new:
            _append_merged(ops, "insert", "".join(mid_new))
    elif mid_orig or mid_new:
        matcher = SequenceMatcher(a=mid_orig, b=mid_new, autojunk=False)
        for tag, i1, i2, j1, j2 in matcher.get_opcodes():
            if tag == "equal":
                _append_merged(ops, "equal", "".join(mid_orig[i1:i2]))
            elif tag == "delete":
                _append_merged(ops, "delete", "".join(mid_orig[i1:i2]))
            elif tag == "insert":
                _append_merged(ops, "insert", "".join(mid_new[j1:j2]))
            elif tag == "replace":
                _append_merged(ops, "delete", "".join(mid_orig[i1:i2]))
                _append_merged(ops, "insert", "".join(mid_new[j1:j2]))

    if suffix > 0:
        _append_merged(ops, "equal", "".join(orig_tokens[len(orig_tokens) - suffix :]))

    return ops


def _append_merged(ops: list[DiffOp], op: str, text: str) -> None:
    if not text:
        return
    if ops and ops[-1].op == op:
        ops[-1] = DiffOp(op=ops[-1].op, text=ops[-1].text + text)
    else:
        ops.append(DiffOp(op=op, text=text))  # type: ignore[arg-type]
