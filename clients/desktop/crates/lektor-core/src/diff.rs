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
#[allow(clippy::too_many_lines)]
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

    let orig_all = tokenize_preserving_whitespace(original);
    let next_all = tokenize_preserving_whitespace(rewritten);

    // Trim identical prefix/suffix tokens before computing the bounded LCS table so small edits
    // in long paragraphs stay word-granular even above 500 tokens.
    let mut prefix = 0usize;
    let min_len = orig_all.len().min(next_all.len());
    while prefix < min_len && orig_all[prefix] == next_all[prefix] {
        prefix += 1;
    }
    let mut suffix = 0usize;
    while suffix < (orig_all.len() - prefix)
        && suffix < (next_all.len() - prefix)
        && orig_all[orig_all.len() - 1 - suffix] == next_all[next_all.len() - 1 - suffix]
    {
        suffix += 1;
    }

    let orig_tokens = &orig_all[prefix..orig_all.len() - suffix];
    let next_tokens = &next_all[prefix..next_all.len() - suffix];
    let prefix_str: String = orig_all[..prefix].concat();
    let suffix_str: String = orig_all[orig_all.len() - suffix..].concat();
    let rows = orig_tokens.len();
    let cols_len = next_tokens.len();

    if rows.saturating_mul(cols_len) > MAX_LCS_CELLS {
        let mut fallback = Vec::new();
        if !prefix_str.is_empty() {
            fallback.push(DiffSegment {
                op: DiffOp::Equal,
                text: prefix_str,
            });
        }
        let mid_orig: String = orig_tokens.concat();
        let mid_next: String = next_tokens.concat();
        if !mid_orig.is_empty() {
            fallback.push(DiffSegment {
                op: DiffOp::Delete,
                text: mid_orig,
            });
        }
        if !mid_next.is_empty() {
            fallback.push(DiffSegment {
                op: DiffOp::Insert,
                text: mid_next,
            });
        }
        if !suffix_str.is_empty() {
            fallback.push(DiffSegment {
                op: DiffOp::Equal,
                text: suffix_str,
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
    if !prefix_str.is_empty() {
        push_merged(&mut raw, DiffOp::Equal, &prefix_str);
    }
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
    if !suffix_str.is_empty() {
        push_merged(&mut raw, DiffOp::Equal, &suffix_str);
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
        let segments = compute_word_diff(big_a.trim_end(), big_b.trim_end());
        assert_eq!(segments.len(), 2);
        assert_eq!(segments[0].op, DiffOp::Delete);
        assert_eq!(segments[1].op, DiffOp::Insert);

        // With prefix/suffix trimming, a small edit in a huge document still produces an exact surgical diff.
        let prefix = "same ".repeat(350);
        let suffix = "tail ".repeat(350);
        let surgical = compute_word_diff(
            &format!("{prefix}typo {suffix}"),
            &format!("{prefix}fixed {suffix}"),
        );
        assert!(surgical
            .iter()
            .any(|s| s.op == DiffOp::Equal && s.text.contains("same")));
        assert!(surgical
            .iter()
            .any(|s| s.op == DiffOp::Delete && s.text == "typo"));
        assert!(surgical
            .iter()
            .any(|s| s.op == DiffOp::Insert && s.text == "fixed"));
    }
}
