#!/usr/bin/env python3
"""Validate all community UI localization packs in locales/*.json against locales/en.json.

Ensures 1:1 key parity, non-empty string values, and matching {placeholder} tokens so
community contributors can drop in a new locales/<code>.json file with confidence.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

PLACEHOLDER_RE = re.compile(r"\{[a-zA-Z0-9_]+\}")


def main() -> int:
    repo_root = Path(__file__).resolve().parent.parent
    locales_dir = repo_root / "locales"
    en_path = locales_dir / "en.json"
    if not en_path.exists():
        print("ERROR: locales/en.json not found", file=sys.stderr)
        return 1

    en_data = json.loads(en_path.read_text(encoding="utf-8"))
    en_keys = {k: v for k, v in en_data.items() if k != "_meta"}

    errors: list[str] = []
    checked = 0
    for path in sorted(locales_dir.glob("*.json")):
        if path.name == "en.json":
            continue
        checked += 1
        data = json.loads(path.read_text(encoding="utf-8"))
        keys = {k: v for k, v in data.items() if k != "_meta"}

        missing = sorted(set(en_keys) - set(keys))
        extra = sorted(set(keys) - set(en_keys))
        if missing:
            errors.append(f"{path.name}: missing keys: {', '.join(missing)}")
        if extra:
            errors.append(f"{path.name}: unknown extra keys: {', '.join(extra)}")

        for key, en_val in en_keys.items():
            if key not in keys:
                continue
            val = keys[key]
            if not isinstance(val, str) or not val.strip():
                errors.append(f"{path.name}: key '{key}' must be a non-empty string")
                continue
            en_ph = set(PLACEHOLDER_RE.findall(str(en_val)))
            loc_ph = set(PLACEHOLDER_RE.findall(val))
            if en_ph != loc_ph:
                errors.append(
                    f"{path.name}: key '{key}' placeholder mismatch (expected {sorted(en_ph)}, got {sorted(loc_ph)})"
                )

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    print(f"✓ Validated {checked} locale pack(s) against locales/en.json ({len(en_keys)} keys)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
