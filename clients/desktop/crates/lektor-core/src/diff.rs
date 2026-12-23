use serde::{Deserialize, Serialize};

/// Bounded dynamic-programming cell budget (`250,000` cells) to prevent memory/CPU `DoS` on huge inputs.
const MAX_LCS_CELLS: usize = 250_000;

/// Operation type for a word-level diff segment.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum DiffOp {
    Equal,
    Delete,
    Insert,
}

/// Single word-level diff segment.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DiffSegment {
    pub op: DiffOp,
    pub text: String,
}

/// Splits text into alternating word/whitespace tokens so punctuation and spacing reconstruct losslessly.
fn tokenize_preserving_whitespace(text: &str) -> Vec<&str> {
    let mut tokens = Vec::new();
    let mut start = 0;
    let mut prev_was_ws: Option<bool> = None;

    for (idx, ch) in text.char_indices() {
        let cur_ws = ch.is_whitespace();
        if let Some(was_ws) = prev_was_ws {
            if was_ws != cur_ws {
                tokens.push(&text[start..idx]);
                start = idx;
            }
        }
        prev_was_ws = Some(cur_ws);
    }
    if start < text.len() {
        tokens.push(&text[start..]);
    }
    tokens
}

/// Computes a bounded word-level diff between `original` and `rewritten`.
///
/// Falls back cleanly to a whole-block Delete+Insert when `m * n > 250,000` cells so huge
/// documents can never exhaust RAM or freeze the UI.
pub fn compute_word_diff(original: &str, rewritten: &str) -> Vec<DiffSegment> {
    if original == rewritten {
        if original.is_empty() {
            return Vec::new();
        }
        return vec![DiffSegment {
            op: DiffOp::Equal,
            text: original.to_owned(),
        }];
    }

    let orig_tokens = tokenize_preserving_whitespace(original);
    let next_tokens = tokenize_preserving_whitespace(rewritten);
    let rows = orig_tokens.len();
    let cols_len = next_tokens.len();

    if rows.saturating_mul(cols_len) > MAX_LCS_CELLS {
        let mut fallback = Vec::new();
        if !original.is_empty() {
            fallback.push(DiffSegment {
                op: DiffOp::Delete,
                text: original.to_owned(),
            });
        }
        if !rewritten.is_empty() {
            fallback.push(DiffSegment {
                op: DiffOp::Insert,
                text: rewritten.to_owned(),
            });
        }
        return fallback;
    }

    let stride = cols_len + 1;
    let mut dp = vec![0u32; (rows + 1) * stride];
    for row in (0..rows).rev() {
        for col in (0..cols_len).rev() {
            let val = if orig_tokens[row] == next_tokens[col] {
                dp[(row + 1) * stride + (col + 1)] + 1
            } else {
                dp[(row + 1) * stride + col].max(dp[row * stride + (col + 1)])
            };
            dp[row * stride + col] = val;
        }
    }

    let mut raw: Vec<DiffSegment> = Vec::new();
    let mut row = 0;
    let mut col = 0;
    while row < rows && col < cols_len {
        if orig_tokens[row] == next_tokens[col] {
            push_merged(&mut raw, DiffOp::Equal, orig_tokens[row]);
            row += 1;
            col += 1;
        } else if dp[(row + 1) * stride + col] >= dp[row * stride + (col + 1)] {
            push_merged(&mut raw, DiffOp::Delete, orig_tokens[row]);
            row += 1;
        } else {
            push_merged(&mut raw, DiffOp::Insert, next_tokens[col]);
            col += 1;
        }
    }
    while row < rows {
        push_merged(&mut raw, DiffOp::Delete, orig_tokens[row]);
        row += 1;
    }
    while col < cols_len {
        push_merged(&mut raw, DiffOp::Insert, next_tokens[col]);
        col += 1;
    }
    raw
}

fn push_merged(out: &mut Vec<DiffSegment>, op: DiffOp, piece: &str) {
    if let Some(last) = out.last_mut() {
        if last.op == op {
            last.text.push_str(piece);
            return;
        }
    }
    out.push(DiffSegment {
        op,
        text: piece.to_owned(),
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reconstructs_rewritten_text_losslessly() {
        let orig = "I has went to the store yesterday.";
        let fixed = "I went to the store yesterday.";
        let segments = compute_word_diff(orig, fixed);

        let reconstructed_orig: String = segments
            .iter()
            .filter(|s| s.op != DiffOp::Insert)
            .map(|s| s.text.as_str())
            .collect();
        let reconstructed_fixed: String = segments
            .iter()
            .filter(|s| s.op != DiffOp::Delete)
            .map(|s| s.text.as_str())
            .collect();

        assert_eq!(reconstructed_orig, orig);
        assert_eq!(reconstructed_fixed, fixed);
    }

    #[test]
    fn huge_diff_respects_250k_cell_budget() {
        let big_a = "word ".repeat(600);
        let big_b = "other ".repeat(600);
        let segments = compute_word_diff(&big_a, &big_b);
        assert_eq!(segments.len(), 2);
        assert_eq!(segments[0].op, DiffOp::Delete);
        assert_eq!(segments[1].op, DiffOp::Insert);
    }
}
