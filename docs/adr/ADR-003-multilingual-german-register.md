# ADR-003: Bilingual English & German Register Handling

- **Status:** Accepted
- **Date:** 2026-12-10

## Context
English-only system prompts frequently cause LLMs to translate German input into English or corrupt German formality (`Sie` vs. `du`), capitalization, and compound words.

## Decision
Make `language` (`auto` | `en` | `de`) and `formality` (`auto` | `formal` | `informal`) first-class domain fields:
- `auto` explicitly locks output to the detected input language (forbidding translation).
- `de` enforces *Neue deutsche Rechtschreibung* and proper noun/compound capitalization.
- `formality` controls German `Sie` vs. `du` (preserving existing register in `auto` mode).
- Word-level diff tokenization uses Unicode-aware regex (`\s+|\w+|[^\w\s]`) to preserve umlauts (`ä, ö, ü, ß`).

## Consequences
- High-quality German and English rewrites from day 1 with zero accidental translations.
