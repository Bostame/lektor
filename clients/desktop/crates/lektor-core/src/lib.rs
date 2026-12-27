#![forbid(unsafe_code)]

//! Pure, zero-I/O domain engine for the Lektor Windows & Linux desktop app.
//!
//! Mirrors `clients/macos/Sources/LektorCore/` and `gateway/src/lektor_gateway/domain/`:
//! - Zero network or filesystem I/O
//! - Zero `unsafe` code (`#![forbid(unsafe_code)]`)
//! - Strict input/diff bounds (`8,000`-char AI limit, `12,000`-char live scan cap, `250k`-cell LCS cap)

pub mod checker;
pub mod diff;
pub mod languages;
pub mod security;
pub mod updater;

pub use checker::{apply_all_auto_fixes, check_local, merge_hints, HintKind, LocalHint};
pub use diff::{compute_word_diff, DiffOp, DiffSegment};
pub use languages::{
    language_meta, looks_likely_german, normalize_language_pair, resolve_translation_target,
    supported_languages, FormalityLevel, LanguageCode, LanguageMeta, RewriteMode,
};
pub use security::{
    is_hijacked_output, is_private_or_local_host, sanitize_instruction, sanitize_protected_terms,
    strip_chat_preamble, validate_endpoint_url, wrap_user_text, InstructionResult,
    MAX_AI_INPUT_CHARS, MAX_LIVE_SCAN_CHARS,
};
pub use updater::{
    is_newer_version, parse_expected_sha256, parse_github_release_json, sha256_hex, ReleaseInfo,
};
