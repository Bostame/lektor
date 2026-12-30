#!/usr/bin/env python3
"""Verify parity between canonical spec/*.json and Python, Rust, Swift, and JS runtimes.

Zero external dependencies (stdlib only). Designed to stay resilient across Phase 9
module splits by discovering LANGUAGE_META / PROMPT_SPECS / LanguageCode / LANG_META
inside their respective domain/client directories rather than hardcoding single monoliths.
"""

from __future__ import annotations

import ast
import json
import re
import sys
from pathlib import Path
from typing import Any


def _load_json(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text(encoding="utf-8"))


def _validate_spec_integrity(
    lang_spec: dict[str, Any], mode_spec: dict[str, Any], errors: list[str]
) -> None:
    langs = lang_spec.get("languages", [])
    codes = [item["code"] for item in langs]
    if len(codes) != len(set(codes)):
        errors.append("spec/languages.json: duplicate language codes")
    for item in langs:
        code = item["code"]
        expected_lt = item["lt_code"] is not None
        if item["supports_languagetool"] != expected_lt:
            errors.append(
                f"spec/languages.json[{code}]: supports_languagetool={item['supports_languagetool']} "
                f"does not match lt_code={item['lt_code']!r}"
            )
    default_pair = lang_spec.get("_meta", {}).get("default_pair", [])
    if len(default_pair) != 2 or any(c not in codes for c in default_pair):
        errors.append(f"spec/languages.json: invalid default_pair {default_pair!r}")

    pillars = set(mode_spec.get("_meta", {}).get("pillars", []))
    modes = mode_spec.get("modes", [])
    mode_ids = [item["id"] for item in modes]
    if len(mode_ids) != len(set(mode_ids)):
        errors.append("spec/modes.json: duplicate mode IDs")
    for item in modes:
        if item["pillar"] not in pillars:
            errors.append(
                f"spec/modes.json[{item['id']}]: pillar {item['pillar']!r} not in _meta.pillars"
            )
    formality = mode_spec.get("formality_levels", [])
    if not formality or len(formality) != len(set(formality)):
        errors.append(f"spec/modes.json: invalid formality_levels {formality!r}")


def _extract_python_enums(domain_dir: Path) -> dict[str, list[str]]:
    enums: dict[str, list[str]] = {}
    for py_file in sorted(domain_dir.rglob("*.py")):
        tree = ast.parse(py_file.read_text(encoding="utf-8"), filename=str(py_file))
        for node in tree.body:
            if isinstance(node, ast.ClassDef) and node.name in {
                "LanguageCode",
                "RewriteMode",
                "FormalityLevel",
            }:
                values: list[str] = []
                for stmt in node.body:
                    if (
                        isinstance(stmt, ast.Assign)
                        and len(stmt.targets) == 1
                        and isinstance(stmt.value, ast.Constant)
                        and isinstance(stmt.value.value, str)
                    ):
                        values.append(stmt.value.value)
                enums[node.name] = values
    return enums


def _extract_python_dict_calls(
    domain_dir: Path, var_name: str, key_prefix: str
) -> dict[str, dict[str, Any]] | None:
    for py_file in sorted(domain_dir.rglob("*.py")):
        tree = ast.parse(py_file.read_text(encoding="utf-8"), filename=str(py_file))
        for node in tree.body:
            value: ast.expr | None = None
            if (
                (
                    isinstance(node, ast.AnnAssign)
                    and isinstance(node.target, ast.Name)
                    and node.target.id == var_name
                )
                or (
                    isinstance(node, ast.Assign)
                    and len(node.targets) == 1
                    and isinstance(node.targets[0], ast.Name)
                    and node.targets[0].id == var_name
                )
            ):
                value = node.value
            if not isinstance(value, ast.Dict):
                continue
            out: dict[str, dict[str, Any]] = {}
            for k_node, v_node in zip(value.keys, value.values, strict=True):
                if (
                    isinstance(k_node, ast.Attribute)
                    and isinstance(k_node.value, ast.Name)
                    and k_node.value.id == key_prefix
                    and isinstance(v_node, ast.Call)
                ):
                    fields: dict[str, Any] = {}
                    for kw in v_node.keywords:
                        if kw.arg is None:
                            continue
                        if isinstance(kw.value, ast.Constant):
                            fields[kw.arg] = kw.value.value
                        elif isinstance(kw.value, ast.Attribute):
                            fields[kw.arg] = kw.value.attr
                    out[k_node.attr] = fields
            return out
    return None


def _check_python(
    repo_root: Path,
    langs: list[dict[str, Any]],
    modes: list[dict[str, Any]],
    formality_levels: list[str],
    errors: list[str],
) -> None:
    domain_dir = repo_root / "gateway" / "src" / "lektor_gateway" / "domain"
    enums = _extract_python_enums(domain_dir)

    expected_langs = ["auto"] + [item["code"] for item in langs]
    if enums.get("LanguageCode") != expected_langs:
        errors.append(
            f"python LanguageCode mismatch: got {enums.get('LanguageCode')!r}, expected {expected_langs!r}"
        )

    expected_modes = [item["id"] for item in modes]
    if enums.get("RewriteMode") != expected_modes:
        errors.append(
            f"python RewriteMode mismatch: got {enums.get('RewriteMode')!r}, expected {expected_modes!r}"
        )

    if enums.get("FormalityLevel") != formality_levels:
        errors.append(
            f"python FormalityLevel mismatch: got {enums.get('FormalityLevel')!r}, "
            f"expected {formality_levels!r}"
        )

    py_lang_meta = _extract_python_dict_calls(domain_dir, "LANGUAGE_META", "LanguageCode")
    if py_lang_meta is None:
        errors.append("python: LANGUAGE_META not found in domain/*.py")
    else:
        expected_py_lang_keys = [item["code"].upper() for item in langs]
        if list(py_lang_meta.keys()) != expected_py_lang_keys:
            errors.append(
                f"python LANGUAGE_META keys mismatch: got {list(py_lang_meta.keys())!r}, "
                f"expected {expected_py_lang_keys!r}"
            )
        for item in langs:
            key = item["code"].upper()
            meta = py_lang_meta.get(key)
            if meta is None:
                errors.append(f"python LANGUAGE_META: missing {key}")
                continue
            for field, expected in [
                ("name", item["name"]),
                ("deepl_target", item["deepl_target"]),
                ("deepl_supports_formality", item["deepl_supports_formality"]),
                ("lt_code", item["lt_code"]),
                ("supports_harper", item["supports_harper"]),
            ]:
                actual = meta.get(field, False if field == "supports_harper" else None)
                if actual != expected:
                    errors.append(
                        f"python LANGUAGE_META[{key}].{field}: got {actual!r}, expected {expected!r}"
                    )
            if meta.get("native_name") and meta["native_name"] != item["native_name"]:
                errors.append(
                    f"python LANGUAGE_META[{key}].native_name: got {meta['native_name']!r}, "
                    f"expected {item['native_name']!r}"
                )

    py_prompt_specs = _extract_python_dict_calls(domain_dir, "PROMPT_SPECS", "RewriteMode")
    if py_prompt_specs is None:
        errors.append("python: PROMPT_SPECS not found in domain/*.py")
    else:
        expected_py_mode_keys = [item["id"].upper() for item in modes]
        if list(py_prompt_specs.keys()) != expected_py_mode_keys:
            errors.append(
                f"python PROMPT_SPECS keys mismatch: got {list(py_prompt_specs.keys())!r}, "
                f"expected {expected_py_mode_keys!r}"
            )
        for item in modes:
            key = item["id"].upper()
            spec = py_prompt_specs.get(key)
            if spec is None:
                errors.append(f"python PROMPT_SPECS: missing {key}")
                continue
            if spec.get("label") != item["label"]:
                errors.append(
                    f"python PROMPT_SPECS[{key}].label: got {spec.get('label')!r}, "
                    f"expected {item['label']!r}"
                )
            if spec.get("temperature") != item["temperature"]:
                errors.append(
                    f"python PROMPT_SPECS[{key}].temperature: got {spec.get('temperature')!r}, "
                    f"expected {item['temperature']!r}"
                )


def _parse_rust_opt_str(val: str) -> str | None:
    val = val.strip()
    if val == "None":
        return None
    m = re.fullmatch(r'Some\("((?:\\.|[^"\\])*)"\)', val)
    if not m:
        raise ValueError(f"Unrecognized Rust Option<&str>: {val!r}")
    return m.group(1)


def _parse_rust_str(val: str) -> str:
    m = re.fullmatch(r'"((?:\\.|[^"\\])*)"', val.strip())
    if not m:
        raise ValueError(f"Unrecognized Rust &str: {val!r}")
    return m.group(1)


def _parse_rust_bool(val: str) -> bool:
    v = val.strip()
    if v == "true":
        return True
    if v == "false":
        return False
    raise ValueError(f"Unrecognized Rust bool: {val!r}")


def _extract_rust_enum_variants(src: str, enum_name: str) -> list[str]:
    m = re.search(rf"pub enum {enum_name}\s*\{{([^}}]*)\}}", src, re.DOTALL)
    if not m:
        return []
    variants: list[str] = []
    for raw_line in m.group(1).splitlines():
        line = re.sub(r"//.*", "", raw_line).strip()
        if not line or line.startswith("#["):
            continue
        vm = re.match(r"([A-Za-z_][A-Za-z0-9_]*)\s*,?", line)
        if vm:
            variants.append(vm.group(1))
    return variants


def _to_snake_case(name: str) -> str:
    return re.sub(r"(?<!^)(?=[A-Z])", "_", name).lower()


def _check_rust(
    repo_root: Path,
    langs: list[dict[str, Any]],
    modes: list[dict[str, Any]],
    formality_levels: list[str],
    errors: list[str],
) -> None:
    lang_rs = repo_root / "clients" / "desktop" / "crates" / "lektor-core" / "src" / "languages.rs"
    src = lang_rs.read_text(encoding="utf-8")

    rust_langs = [v.lower() for v in _extract_rust_enum_variants(src, "LanguageCode")]
    expected_langs = ["auto"] + [item["code"] for item in langs]
    if rust_langs != expected_langs:
        errors.append(
            f"rust LanguageCode mismatch: got {rust_langs!r}, expected {expected_langs!r}"
        )

    rust_mode_variants = _extract_rust_enum_variants(src, "RewriteMode")
    # Clarity maps to canonical improve_clarity via #[serde(rename = "improve_clarity")]
    rust_modes = [
        "improve_clarity" if v == "Clarity" else _to_snake_case(v)
        for v in rust_mode_variants
    ]
    expected_modes = [item["id"] for item in modes]
    if rust_modes != expected_modes:
        errors.append(f"rust RewriteMode mismatch: got {rust_modes!r}, expected {expected_modes!r}")

    rust_formality = [v.lower() for v in _extract_rust_enum_variants(src, "FormalityLevel")]
    if rust_formality != formality_levels:
        errors.append(
            f"rust FormalityLevel mismatch: got {rust_formality!r}, expected {formality_levels!r}"
        )

    arr_match = re.search(r"const LANGUAGES:\s*\[LanguageMeta;\s*\d+\]\s*=\s*\[([\s\S]*?)\n\];", src)
    if not arr_match:
        errors.append("rust: const LANGUAGES array not found in languages.rs")
        return

    blocks = re.findall(r"LanguageMeta\s*\{([\s\S]*?)\}", arr_match.group(1))
    rust_meta: dict[str, dict[str, Any]] = {}
    for block in blocks:
        fields: dict[str, str] = {}
        for line in block.splitlines():
            clean = re.sub(r"//.*", "", line).strip().rstrip(",")
            if ":" not in clean:
                continue
            k, v = clean.split(":", 1)
            fields[k.strip()] = v.strip()
        code = _parse_rust_str(fields["code_str"])
        rust_meta[code] = {
            "name": _parse_rust_str(fields["name"]),
            "native_name": _parse_rust_str(fields["native_name"]),
            "deepl_target": _parse_rust_opt_str(fields["deepl_target"]),
            "deepl_supports_formality": _parse_rust_bool(fields["deepl_supports_formality"]),
            "supports_languagetool": _parse_rust_bool(fields["supports_languagetool"]),
            "supports_harper": _parse_rust_bool(fields["supports_harper"]),
            "formal_label": _parse_rust_opt_str(fields["formal_label"]),
            "informal_label": _parse_rust_opt_str(fields["informal_label"]),
        }

    if list(rust_meta.keys()) != [item["code"] for item in langs]:
        errors.append(
            f"rust LANGUAGES order mismatch: got {list(rust_meta.keys())!r}, "
            f"expected {[item['code'] for item in langs]!r}"
        )
    for item in langs:
        code = item["code"]
        meta = rust_meta.get(code)
        if meta is None:
            continue
        for field in (
            "name",
            "native_name",
            "deepl_target",
            "deepl_supports_formality",
            "supports_languagetool",
            "supports_harper",
            "formal_label",
            "informal_label",
        ):
            if meta[field] != item[field]:
                errors.append(
                    f"rust LANGUAGES[{code}].{field}: got {meta[field]!r}, expected {item[field]!r}"
                )


def _extract_brace_body(src: str, open_brace_idx: int) -> str:
    depth = 0
    for pos in range(open_brace_idx, len(src)):
        ch = src[pos]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return src[open_brace_idx + 1 : pos]
    return ""


def _extract_swift_enum_block(swift_sources: str, enum_name: str) -> str:
    blocks: list[str] = []
    pattern = re.compile(rf"\b(?:enum|extension)\s+{enum_name}\b[^{{]*\{{")
    for m in pattern.finditer(swift_sources):
        body = _extract_brace_body(swift_sources, m.end() - 1)
        if body:
            blocks.append(body)
    return "\n".join(blocks)


def _extract_swift_case_raw_values(block: str) -> dict[str, str]:
    pairs: dict[str, str] = {}
    for m in re.finditer(
        r'^\s*case\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*"([^"]+)"', block, re.MULTILINE
    ):
        pairs[m.group(1)] = m.group(2)
    return pairs


def _extract_swift_switch_returns(block: str, prop_name: str) -> dict[str, str | None]:
    m = re.search(rf"var\s+{prop_name}\s*:[^{{]+\{{\s*switch\s+self\s*\{{([\s\S]*?)\n\s*\}}", block)
    if not m:
        return {}
    out: dict[str, str | None] = {}
    for cm in re.finditer(r"(?:case\s+([^:]+)|(default)):\s*return\s+([^\n]+)", m.group(1)):
        raw_cases = (
            ["default"]
            if cm.group(2)
            else [c.strip().lstrip(".") for c in cm.group(1).split(",")]
        )
        raw_val = cm.group(3).strip()
        if raw_val == "nil":
            parsed: str | None = None
        elif raw_val in {"true", "false"}:
            parsed = raw_val
        else:
            sm = re.fullmatch(r'"((?:\\.|[^"\\])*)"', raw_val)
            parsed = sm.group(1) if sm else raw_val
        for rc in raw_cases:
            out[rc] = parsed
    return out


def _check_swift(
    repo_root: Path,
    langs: list[dict[str, Any]],
    modes: list[dict[str, Any]],
    formality_levels: list[str],
    errors: list[str],
) -> None:
    mac_dir = repo_root / "clients" / "macos" / "Sources" / "LektorMac"
    swift_src = "\n".join(p.read_text(encoding="utf-8") for p in sorted(mac_dir.rglob("*.swift")))

    lang_block = _extract_swift_enum_block(swift_src, "LanguageCode")
    if not lang_block:
        errors.append("swift: enum LanguageCode not found under clients/macos/Sources/LektorMac")
        return
    lang_cases = _extract_swift_case_raw_values(lang_block)
    expected_langs = ["auto"] + [item["code"] for item in langs]
    if list(lang_cases.values()) != expected_langs:
        errors.append(
            f"swift LanguageCode mismatch: got {list(lang_cases.values())!r}, "
            f"expected {expected_langs!r}"
        )

    deepl_targets = _extract_swift_switch_returns(lang_block, "deeplTarget")
    deepl_formality = _extract_swift_switch_returns(lang_block, "deeplSupportsFormality")
    display_names = _extract_swift_switch_returns(lang_block, "displayName")
    for prop_label, extracted in [
        ("LanguageCode.deeplTarget", deepl_targets),
        ("LanguageCode.deeplSupportsFormality", deepl_formality),
        ("LanguageCode.displayName", display_names),
    ]:
        if not extracted:
            errors.append(f"swift: failed to parse switch cases for {prop_label}")
    for item in langs:
        code = item["code"]
        expected_target = item["deepl_target"]
        if deepl_targets.get(code) != expected_target:
            errors.append(
                f"swift LanguageCode.{code}.deeplTarget: got {deepl_targets.get(code)!r}, "
                f"expected {expected_target!r}"
            )
        actual_form = deepl_formality.get(code, deepl_formality.get("default")) == "true"
        if actual_form != item["deepl_supports_formality"]:
            errors.append(
                f"swift LanguageCode.{code}.deeplSupportsFormality: got {actual_form!r}, "
                f"expected {item['deepl_supports_formality']!r}"
            )
        actual_name = display_names.get(code) or ""
        base_name = actual_name.split(" (", 1)[0]
        if base_name != item["name"]:
            errors.append(
                f"swift LanguageCode.{code}.displayName base: got {base_name!r}, "
                f"expected {item['name']!r}"
            )

    mode_block = _extract_swift_enum_block(swift_src, "RewriteMode")
    if not mode_block:
        errors.append("swift: enum RewriteMode not found")
        return
    mode_cases = _extract_swift_case_raw_values(mode_block)
    if list(mode_cases.values()) != [item["id"] for item in modes]:
        errors.append(
            f"swift RewriteMode mismatch: got {list(mode_cases.values())!r}, "
            f"expected {[item['id'] for item in modes]!r}"
        )
    labels = _extract_swift_switch_returns(mode_block, "label")
    short_labels = _extract_swift_switch_returns(mode_block, "shortLabel")
    for prop_label, extracted in [
        ("RewriteMode.label", labels),
        ("RewriteMode.shortLabel", short_labels),
    ]:
        if not extracted:
            errors.append(f"swift: failed to parse switch cases for {prop_label}")
    id_to_case = {v: k for k, v in mode_cases.items()}
    for item in modes:
        case_name = id_to_case.get(item["id"])
        if not case_name:
            continue
        if labels.get(case_name) != item["label"]:
            errors.append(
                f"swift RewriteMode.{case_name}.label: got {labels.get(case_name)!r}, "
                f"expected {item['label']!r}"
            )
        if short_labels.get(case_name) != item["short_label"]:
            errors.append(
                f"swift RewriteMode.{case_name}.shortLabel: got {short_labels.get(case_name)!r}, "
                f"expected {item['short_label']!r}"
            )

    form_block = _extract_swift_enum_block(swift_src, "FormalityLevel")
    form_cases = _extract_swift_case_raw_values(form_block)
    if list(form_cases.values()) != formality_levels:
        errors.append(
            f"swift FormalityLevel mismatch: got {list(form_cases.values())!r}, "
            f"expected {formality_levels!r}"
        )


def _check_browser_and_pwa(
    repo_root: Path,
    langs: list[dict[str, Any]],
    modes: list[dict[str, Any]],
    formality_levels: list[str],
    errors: list[str],
) -> None:
    expected_codes = [item["code"] for item in langs]
    expected_styles = [item["id"] for item in modes if item["pillar"] == "rewrite"]

    browser_dir = repo_root / "clients" / "browser"
    lang_meta_block: str | None = None
    browser_scripts = sorted(
        p
        for p in browser_dir.rglob("*")
        if p.is_file()
        and p.suffix in {".js", ".mjs"}
        and "vendor" not in p.parts
        and not p.name.endswith(".test.mjs")
    )
    for js_file in browser_scripts:
        src = js_file.read_text(encoding="utf-8")
        m = re.search(r"const LANG_META\s*=\s*\{([\s\S]*?)\n\};", src)
        if m:
            lang_meta_block = m.group(1)
            break

    if lang_meta_block is None:
        errors.append("browser: const LANG_META not found in clients/browser/**/*.js")
    else:
        js_entries: dict[str, dict[str, Any]] = {}
        for line in lang_meta_block.splitlines():
            em = re.match(
                r'^\s*([a-z]{2}):\s*\{\s*name:\s*"([^"]+)".*?deepl:\s*(null|"[^"]+"),\s*'
                r"deeplFormality:\s*(true|false)",
                line,
            )
            if em:
                code, name, deepl_raw, deepl_form = em.groups()
                js_entries[code] = {
                    "name": name.split(" (", 1)[0],
                    "deepl_target": None if deepl_raw == "null" else deepl_raw.strip('"'),
                    "deepl_supports_formality": deepl_form == "true",
                }
        if list(js_entries.keys()) != expected_codes:
            errors.append(
                f"browser LANG_META codes mismatch: got {list(js_entries.keys())!r}, "
                f"expected {expected_codes!r}"
            )
        for item in langs:
            code = item["code"]
            actual = js_entries.get(code)
            if actual is None:
                continue
            for field in ("name", "deepl_target", "deepl_supports_formality"):
                if actual[field] != item[field]:
                    errors.append(
                        f"browser LANG_META[{code}].{field}: got {actual[field]!r}, "
                        f"expected {item[field]!r}"
                    )

    for html_label, html_path, select_ids in [
        (
            "browser popup.html",
            browser_dir / "popup.html",
            ("primaryLanguage", "secondaryLanguage"),
        ),
        (
            "pwa app.html",
            repo_root / "gateway" / "src" / "lektor_gateway" / "web" / "app.html",
            ("primaryLangSelect", "secondaryLangSelect"),
        ),
    ]:
        html = html_path.read_text(encoding="utf-8")
        for sel_id in select_ids:
            sm = re.search(rf'<select[^>]*id="{sel_id}"[^>]*>([\s\S]*?)</select>', html)
            if not sm:
                errors.append(f"{html_label}: <select id='{sel_id}'> not found")
                continue
            opts = re.findall(r'<option\s+value="([a-z]{2})"([^>]*)>', sm.group(1))
            opt_codes = [c for c, _ in opts]
            if opt_codes != expected_codes:
                errors.append(
                    f"{html_label} #{sel_id}: options {opt_codes!r} != {expected_codes!r}"
                )
            if html_label == "browser popup.html":
                for code, attrs in opts:
                    item = next((x for x in langs if x["code"] == code), None)
                    if item is None:
                        continue
                    has_no_deepl = 'data-no-deepl="1"' in attrs
                    expect_no_deepl = item["deepl_target"] is None
                    if has_no_deepl != expect_no_deepl:
                        errors.append(
                            f"{html_label} #{sel_id}[{code}]: data-no-deepl={has_no_deepl} "
                            f"!= {expect_no_deepl}"
                        )

    pwa_js = (
        repo_root / "gateway" / "src" / "lektor_gateway" / "web" / "app.js"
    ).read_text(encoding="utf-8")
    for const_name, expected_list in [
        ("CONCRETE_LANGS", expected_codes),
        ("VALID_TONES", formality_levels),
        ("VALID_STYLES", expected_styles),
    ]:
        cm = re.search(rf"const {const_name}\s*=\s*new Set\(\[([^\]]+)\]\)", pwa_js)
        if not cm:
            errors.append(f"pwa app.js: const {const_name} not found")
            continue
        actual_list = re.findall(r'"([^"]+)"', cm.group(1))
        if actual_list != expected_list:
            errors.append(
                f"pwa app.js {const_name}: got {actual_list!r}, expected {expected_list!r}"
            )


def main() -> int:
    repo_root = Path(__file__).resolve().parent.parent
    lang_spec = _load_json(repo_root / "spec" / "languages.json")
    mode_spec = _load_json(repo_root / "spec" / "modes.json")

    errors: list[str] = []
    _validate_spec_integrity(lang_spec, mode_spec, errors)

    langs = lang_spec["languages"]
    modes = mode_spec["modes"]
    formality_levels = mode_spec["formality_levels"]

    _check_python(repo_root, langs, modes, formality_levels, errors)
    _check_rust(repo_root, langs, modes, formality_levels, errors)
    _check_swift(repo_root, langs, modes, formality_levels, errors)
    _check_browser_and_pwa(repo_root, langs, modes, formality_levels, errors)

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    print(
        f"✓ Spec parity verified across Python, Rust, Swift, Browser & PWA "
        f"({len(langs)} languages, {len(modes)} modes, {len(formality_levels)} formality levels)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
