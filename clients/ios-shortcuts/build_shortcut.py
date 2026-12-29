#!/usr/bin/env python3
"""Generate a zero-secret, auditable Lektor Apple Shortcut (.shortcut) for iOS / iPadOS.

Every action in the distributed `Lektor.shortcut` is generated deterministically from this
readable Python script so anyone can audit the exact behavior before importing.

Features included:
- Native Apple Import Questions (prompts once for Gateway URL & Bearer API Key on import;
  ZERO secrets are stored in the file).
- Automatic input normalization: strips trailing '/' from Gateway URL and accidental
  'Bearer ' prefix from API Key.
- Dual-trigger native input (Share Sheet OR Back Tap / Action Button / Control Center via
  WFWorkflowNoInputBehaviorGetClipboard).
- All 9 desktop AI modes in one compact menu, including '✨ Ask Lektor…' custom instructions
  (URL-encoded automatically and guarded by Lektor Gateway's OWASP LLM01 filter).
- Native scrollable preview alert ('OK' copies to clipboard; 'Cancel' leaves original intact).

Usage:
    python3 clients/ios-shortcuts/build_shortcut.py --output /tmp/Lektor-unsigned.shortcut
    # On macOS, sign for iOS import:
    python3 clients/ios-shortcuts/build_shortcut.py --sign
"""

from __future__ import annotations

import argparse
import plistlib
import subprocess
import tempfile
import uuid
from pathlib import Path

STATIC_MENU_ITEMS: list[tuple[str, str]] = [
    ("✓ Fix", "fix_grammar&formality=auto"),
    ("✎ Rephrase", "rephrase&formality=auto"),
    ("✦ Clarity", "improve_clarity&formality=auto"),
    ("⚡ Concise", "concise&formality=auto"),
    ("👔 Formal", "professional&formality=formal"),
    ("💬 Casual", "casual&formality=informal"),
    ("⇄ Translate", "translate&formality=auto"),
    ("🎓 Academic", "academic&formality=auto"),
]
CUSTOM_LABEL = "✨ Ask Lektor…"


def _deterministic_uuid(name: str) -> str:
    """Stable UUIDv5 so regenerating the template produces reproducible diffs."""
    return str(uuid.uuid5(uuid.NAMESPACE_DNS, f"dev.lektor.ios-shortcut.{name}")).upper()


def build_shortcut_dict() -> dict:
    gw_uuid = _deterministic_uuid("gateway-url")
    key_uuid = _deterministic_uuid("api-key")
    pair_uuid = _deterministic_uuid("language-pair")
    clean_gw_uuid = _deterministic_uuid("clean-gateway-url")
    clean_key_uuid = _deterministic_uuid("clean-api-key")
    clean_pair_uuid = _deterministic_uuid("clean-language-pair")
    menu_group = _deterministic_uuid("menu-group")
    menu_end_uuid = _deterministic_uuid("menu-end")
    ask_uuid = _deterministic_uuid("ask-input")
    enc_uuid = _deterministic_uuid("url-encode")
    plain_input_uuid = _deterministic_uuid("plain-input")
    url_uuid = _deterministic_uuid("download-url")

    actions: list[dict] = [
        # ActionIndex 0 — Import Question 1: Gateway URL (zero secret stored in file)
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.gettext",
            "WFWorkflowActionParameters": {
                "UUID": gw_uuid,
                "CustomOutputName": "Gateway URL",
                "WFTextActionText": "https://lektor.example.com",
            },
        },
        # ActionIndex 1 — Import Question 2: Bearer API Key (zero secret stored in file)
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.gettext",
            "WFWorkflowActionParameters": {
                "UUID": key_uuid,
                "CustomOutputName": "API Key",
                "WFTextActionText": "PASTE_YOUR_LEKTOR_API_KEY",
            },
        },
        # ActionIndex 2 — Import Question 3: Language Pair (e.g. en,de or en,bn)
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.gettext",
            "WFWorkflowActionParameters": {
                "UUID": pair_uuid,
                "CustomOutputName": "Language Pair",
                "WFTextActionText": "en,de",
            },
        },
        # Normalize Gateway URL: strip accidental trailing slash(es)
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.text.replace",
            "WFWorkflowActionParameters": {
                "UUID": clean_gw_uuid,
                "CustomOutputName": "Clean Gateway URL",
                "WFInput": {
                    "Value": {
                        "attachmentsByRange": {
                            "{0, 1}": {
                                "OutputName": "Gateway URL",
                                "OutputUUID": gw_uuid,
                                "Type": "ActionOutput",
                            }
                        },
                        "string": "\ufffc",
                    },
                    "WFSerializationType": "WFTextTokenString",
                },
                "WFReplaceTextFind": r"/+$",
                "WFReplaceTextReplace": "",
                "WFReplaceTextRegularExpression": True,
                "WFReplaceTextCaseSensitive": False,
            },
        },
        # Normalize API Key: strip accidental leading "Bearer " prefix
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.text.replace",
            "WFWorkflowActionParameters": {
                "UUID": clean_key_uuid,
                "CustomOutputName": "Clean API Key",
                "WFInput": {
                    "Value": {
                        "attachmentsByRange": {
                            "{0, 1}": {
                                "OutputName": "API Key",
                                "OutputUUID": key_uuid,
                                "Type": "ActionOutput",
                            }
                        },
                        "string": "\ufffc",
                    },
                    "WFSerializationType": "WFTextTokenString",
                },
                "WFReplaceTextFind": r"^Bearer\s+",
                "WFReplaceTextReplace": "",
                "WFReplaceTextRegularExpression": True,
                "WFReplaceTextCaseSensitive": False,
            },
        },
        # Normalize Language Pair: strip whitespace (iOS keyboard auto-spaces after commas)
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.text.replace",
            "WFWorkflowActionParameters": {
                "UUID": clean_pair_uuid,
                "CustomOutputName": "Clean Language Pair",
                "WFInput": {
                    "Value": {
                        "attachmentsByRange": {
                            "{0, 1}": {
                                "OutputName": "Language Pair",
                                "OutputUUID": pair_uuid,
                                "Type": "ActionOutput",
                            }
                        },
                        "string": "\ufffc",
                    },
                    "WFSerializationType": "WFTextTokenString",
                },
                "WFReplaceTextFind": r"\s+",
                "WFReplaceTextReplace": "",
                "WFReplaceTextRegularExpression": True,
                "WFReplaceTextCaseSensitive": False,
            },
        },
        # Choose Mode Menu (all 9 desktop AI modes in 1 compact sheet)
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.choosefrommenu",
            "WFWorkflowActionParameters": {
                "GroupingIdentifier": menu_group,
                "WFControlFlowMode": 0,
                "WFMenuPrompt": "Lektor",
                "WFMenuItems": [label for label, _ in STATIC_MENU_ITEMS] + [CUSTOM_LABEL],
            },
        },
    ]

    for label, param in STATIC_MENU_ITEMS:
        actions.append(
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.choosefrommenu",
                "WFWorkflowActionParameters": {
                    "GroupingIdentifier": menu_group,
                    "WFControlFlowMode": 1,
                    "WFMenuItemTitle": label,
                },
            }
        )
        actions.append(
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.gettext",
                "WFWorkflowActionParameters": {
                    "WFTextActionText": param,
                },
            }
        )

    # 9th menu branch: ✨ Ask Lektor… (1-line custom instruction, URL-encoded safely)
    inst_prefix = "rephrase&formality=auto&instruction="
    actions.extend(
        [
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.choosefrommenu",
                "WFWorkflowActionParameters": {
                    "GroupingIdentifier": menu_group,
                    "WFControlFlowMode": 1,
                    "WFMenuItemTitle": CUSTOM_LABEL,
                },
            },
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.ask",
                "WFWorkflowActionParameters": {
                    "UUID": ask_uuid,
                    "WFAskActionPrompt": 'Ask Lektor (e.g. "turn into 3 bullets")',
                    "WFInputType": "Text",
                },
            },
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.urlencode",
                "WFWorkflowActionParameters": {
                    "UUID": enc_uuid,
                    "WFEncodeMode": "Encode",
                    "WFInput": {
                        "Value": {
                            "attachmentsByRange": {
                                "{0, 1}": {
                                    "OutputName": "Provided Input",
                                    "OutputUUID": ask_uuid,
                                    "Type": "ActionOutput",
                                }
                            },
                            "string": "\ufffc",
                        },
                        "WFSerializationType": "WFTextTokenString",
                    },
                },
            },
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.gettext",
                "WFWorkflowActionParameters": {
                    "WFTextActionText": {
                        "Value": {
                            "attachmentsByRange": {
                                f"{{{len(inst_prefix)}, 1}}": {
                                    "OutputName": "URL Encoded Text",
                                    "OutputUUID": enc_uuid,
                                    "Type": "ActionOutput",
                                }
                            },
                            "string": f"{inst_prefix}\ufffc",
                        },
                        "WFSerializationType": "WFTextTokenString",
                    }
                },
            },
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.choosefrommenu",
                "WFWorkflowActionParameters": {
                    "GroupingIdentifier": menu_group,
                    "WFControlFlowMode": 2,
                    "UUID": menu_end_uuid,
                },
            },
        ]
    )

    url_mid = "/v1/rewrite/plain?mode="
    second_token_pos = 1 + len(url_mid)
    pair_suffix = "&language=auto&pair="
    third_token_pos = second_token_pos + 1 + len(pair_suffix)
    url_string = f"\ufffc{url_mid}\ufffc{pair_suffix}\ufffc"

    # Coerce clipboard / Share Sheet input (incl. iOS Live Text & Rich Text) to clean UTF-8 plain text
    actions.append(
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.detect.text",
            "WFWorkflowActionParameters": {
                "UUID": plain_input_uuid,
                "CustomOutputName": "Plain Input",
                "WFInput": {
                    "Value": {
                        "Type": "ExtensionInput",
                    },
                    "WFSerializationType": "WFTextTokenAttachment",
                },
            },
        }
    )

    actions.append(
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.downloadurl",
            "WFWorkflowActionParameters": {
                "UUID": url_uuid,
                "WFURL": {
                    "Value": {
                        "attachmentsByRange": {
                            "{0, 1}": {
                                "OutputName": "Clean Gateway URL",
                                "OutputUUID": clean_gw_uuid,
                                "Type": "ActionOutput",
                            },
                            f"{{{second_token_pos}, 1}}": {
                                "OutputName": "Menu Result",
                                "OutputUUID": menu_end_uuid,
                                "Type": "ActionOutput",
                            },
                            f"{{{third_token_pos}, 1}}": {
                                "OutputName": "Clean Language Pair",
                                "OutputUUID": clean_pair_uuid,
                                "Type": "ActionOutput",
                            },
                        },
                        "string": url_string,
                    },
                    "WFSerializationType": "WFTextTokenString",
                },
                "WFHTTPMethod": "POST",
                "WFHTTPBodyType": "File",
                "WFRequestVariable": {
                    "Value": {
                        "OutputName": "Plain Input",
                        "OutputUUID": plain_input_uuid,
                        "Type": "ActionOutput",
                    },
                    "WFSerializationType": "WFTextTokenAttachment",
                },
                "ShowHeaders": True,
                "WFHTTPHeaders": {
                    "Value": {
                        "WFDictionaryFieldValueItems": [
                            {
                                "WFItemType": 0,
                                "WFKey": {
                                    "Value": {"string": "Authorization"},
                                    "WFSerializationType": "WFTextTokenString",
                                },
                                "WFValue": {
                                    "Value": {
                                        "attachmentsByRange": {
                                            "{7, 1}": {
                                                "OutputName": "Clean API Key",
                                                "OutputUUID": clean_key_uuid,
                                                "Type": "ActionOutput",
                                            }
                                        },
                                        "string": "Bearer \ufffc",
                                    },
                                    "WFSerializationType": "WFTextTokenString",
                                },
                            },
                            {
                                "WFItemType": 0,
                                "WFKey": {
                                    "Value": {"string": "Content-Type"},
                                    "WFSerializationType": "WFTextTokenString",
                                },
                                "WFValue": {
                                    "Value": {"string": "text/plain; charset=utf-8"},
                                    "WFSerializationType": "WFTextTokenString",
                                },
                            },
                        ]
                    },
                    "WFSerializationType": "WFDictionaryFieldValue",
                },
            },
        }
    )

    # Native scrollable preview before copying (Cancel preserves original clipboard!)
    actions.append(
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.alert",
            "WFWorkflowActionParameters": {
                "WFAlertActionTitle": "Lektor Preview — Tap OK to Copy",
                "WFAlertActionCancelButtonShown": True,
                "WFAlertActionMessage": {
                    "Value": {
                        "attachmentsByRange": {
                            "{0, 1}": {
                                "OutputName": "Contents of URL",
                                "OutputUUID": url_uuid,
                                "Type": "ActionOutput",
                            }
                        },
                        "string": "\ufffc",
                    },
                    "WFSerializationType": "WFTextTokenString",
                },
            },
        }
    )

    actions.append(
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.setclipboard",
            "WFWorkflowActionParameters": {
                "WFInput": {
                    "Value": {
                        "OutputName": "Contents of URL",
                        "OutputUUID": url_uuid,
                        "Type": "ActionOutput",
                    },
                    "WFSerializationType": "WFTextTokenAttachment",
                }
            },
        }
    )

    return {
        "WFWorkflowActions": actions,
        "WFWorkflowClientVersion": "2605.0.5",
        "WFWorkflowHasOutputFallback": False,
        "WFWorkflowHasShortcutInputVariables": True,
        "WFWorkflowIcon": {
            "WFWorkflowIconGlyphNumber": 59822,
            "WFWorkflowIconStartColor": 4251333119,
        },
        "WFWorkflowImportQuestions": [
            {
                "ActionIndex": 0,
                "Category": "Parameter",
                "DefaultValue": "https://",
                "ParameterKey": "WFTextActionText",
                "Text": "Enter your Lektor Gateway URL (e.g. https://lektor.example.com)",
            },
            {
                "ActionIndex": 1,
                "Category": "Parameter",
                "DefaultValue": "",
                "ParameterKey": "WFTextActionText",
                "Text": "Enter your Lektor Bearer API Key (LEKTOR_API_KEY)",
            },
            {
                "ActionIndex": 2,
                "Category": "Parameter",
                "DefaultValue": "en,de",
                "ParameterKey": "WFTextActionText",
                "Text": "Language pair for Translate (e.g. en,de · en,bn · de,bn · en,fr)",
            },
        ],
        "WFWorkflowInputContentItemClasses": [
            "WFStringContentItem",
            "WFRichTextContentItem",
        ],
        "WFWorkflowMinimumClientVersion": 900,
        "WFWorkflowMinimumClientVersionString": "900",
        "WFWorkflowNoInputBehavior": {
            "Name": "WFWorkflowNoInputBehaviorGetClipboard",
            "Parameters": {},
        },
        "WFWorkflowOutputContentItemClasses": [],
        "WFWorkflowTypes": ["ActionExtension", "NCWidget"],
    }


def build_quick_fix_dict() -> dict:
    """Zero-menu 1-tap Fix shortcut ideal for iPhone Action Button or Double Back Tap."""
    gw_uuid = _deterministic_uuid("qf-gateway-url")
    key_uuid = _deterministic_uuid("qf-api-key")
    clean_gw_uuid = _deterministic_uuid("qf-clean-gateway-url")
    clean_key_uuid = _deterministic_uuid("qf-clean-api-key")
    plain_input_uuid = _deterministic_uuid("qf-plain-input")
    url_uuid = _deterministic_uuid("qf-download-url")

    actions: list[dict] = [
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.gettext",
            "WFWorkflowActionParameters": {
                "UUID": gw_uuid,
                "CustomOutputName": "Gateway URL",
                "WFTextActionText": "https://lektor.example.com",
            },
        },
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.gettext",
            "WFWorkflowActionParameters": {
                "UUID": key_uuid,
                "CustomOutputName": "API Key",
                "WFTextActionText": "PASTE_YOUR_LEKTOR_API_KEY",
            },
        },
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.text.replace",
            "WFWorkflowActionParameters": {
                "UUID": clean_gw_uuid,
                "CustomOutputName": "Clean Gateway URL",
                "WFInput": {
                    "Value": {
                        "attachmentsByRange": {
                            "{0, 1}": {
                                "OutputName": "Gateway URL",
                                "OutputUUID": gw_uuid,
                                "Type": "ActionOutput",
                            }
                        },
                        "string": "\ufffc",
                    },
                    "WFSerializationType": "WFTextTokenString",
                },
                "WFReplaceTextFind": r"/+$",
                "WFReplaceTextReplace": "",
                "WFReplaceTextRegularExpression": True,
                "WFReplaceTextCaseSensitive": False,
            },
        },
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.text.replace",
            "WFWorkflowActionParameters": {
                "UUID": clean_key_uuid,
                "CustomOutputName": "Clean API Key",
                "WFInput": {
                    "Value": {
                        "attachmentsByRange": {
                            "{0, 1}": {
                                "OutputName": "API Key",
                                "OutputUUID": key_uuid,
                                "Type": "ActionOutput",
                            }
                        },
                        "string": "\ufffc",
                    },
                    "WFSerializationType": "WFTextTokenString",
                },
                "WFReplaceTextFind": r"^Bearer\s+",
                "WFReplaceTextReplace": "",
                "WFReplaceTextRegularExpression": True,
                "WFReplaceTextCaseSensitive": False,
            },
        },
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.detect.text",
            "WFWorkflowActionParameters": {
                "UUID": plain_input_uuid,
                "CustomOutputName": "Plain Input",
                "WFInput": {
                    "Value": {"Type": "ExtensionInput"},
                    "WFSerializationType": "WFTextTokenAttachment",
                },
            },
        },
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.downloadurl",
            "WFWorkflowActionParameters": {
                "UUID": url_uuid,
                "WFURL": {
                    "Value": {
                        "attachmentsByRange": {
                            "{0, 1}": {
                                "OutputName": "Clean Gateway URL",
                                "OutputUUID": clean_gw_uuid,
                                "Type": "ActionOutput",
                            }
                        },
                        "string": "\ufffc/v1/rewrite/plain?mode=fix_grammar&formality=auto",
                    },
                    "WFSerializationType": "WFTextTokenString",
                },
                "WFHTTPMethod": "POST",
                "WFHTTPBodyType": "File",
                "WFRequestVariable": {
                    "Value": {
                        "OutputName": "Plain Input",
                        "OutputUUID": plain_input_uuid,
                        "Type": "ActionOutput",
                    },
                    "WFSerializationType": "WFTextTokenAttachment",
                },
                "ShowHeaders": True,
                "WFHTTPHeaders": {
                    "Value": {
                        "WFDictionaryFieldValueItems": [
                            {
                                "WFItemType": 0,
                                "WFKey": {
                                    "Value": {"string": "Authorization"},
                                    "WFSerializationType": "WFTextTokenString",
                                },
                                "WFValue": {
                                    "Value": {
                                        "attachmentsByRange": {
                                            "{7, 1}": {
                                                "OutputName": "Clean API Key",
                                                "OutputUUID": clean_key_uuid,
                                                "Type": "ActionOutput",
                                            }
                                        },
                                        "string": "Bearer \ufffc",
                                    },
                                    "WFSerializationType": "WFTextTokenString",
                                },
                            },
                            {
                                "WFItemType": 0,
                                "WFKey": {
                                    "Value": {"string": "Content-Type"},
                                    "WFSerializationType": "WFTextTokenString",
                                },
                                "WFValue": {
                                    "Value": {"string": "text/plain; charset=utf-8"},
                                    "WFSerializationType": "WFTextTokenString",
                                },
                            },
                        ]
                    },
                    "WFSerializationType": "WFDictionaryFieldValue",
                },
            },
        },
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.setclipboard",
            "WFWorkflowActionParameters": {
                "WFInput": {
                    "Value": {
                        "OutputName": "Contents of URL",
                        "OutputUUID": url_uuid,
                        "Type": "ActionOutput",
                    },
                    "WFSerializationType": "WFTextTokenAttachment",
                }
            },
        },
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.notification",
            "WFWorkflowActionParameters": {
                "WFNotificationActionTitle": "Lektor",
                "WFNotificationActionBody": "Fixed & copied to clipboard ✓",
            },
        },
    ]

    return {
        "WFWorkflowActions": actions,
        "WFWorkflowClientVersion": "2605.0.5",
        "WFWorkflowHasOutputFallback": False,
        "WFWorkflowHasShortcutInputVariables": True,
        "WFWorkflowIcon": {
            "WFWorkflowIconGlyphNumber": 59822,
            "WFWorkflowIconStartColor": 4251333119,
        },
        "WFWorkflowImportQuestions": [
            {
                "ActionIndex": 0,
                "Category": "Parameter",
                "DefaultValue": "https://",
                "ParameterKey": "WFTextActionText",
                "Text": "Enter your Lektor Gateway URL (e.g. https://lektor.example.com)",
            },
            {
                "ActionIndex": 1,
                "Category": "Parameter",
                "DefaultValue": "",
                "ParameterKey": "WFTextActionText",
                "Text": "Enter your Lektor Bearer API Key (LEKTOR_API_KEY)",
            },
        ],
        "WFWorkflowInputContentItemClasses": [
            "WFStringContentItem",
            "WFRichTextContentItem",
        ],
        "WFWorkflowMinimumClientVersion": 900,
        "WFWorkflowMinimumClientVersionString": "900",
        "WFWorkflowNoInputBehavior": {
            "Name": "WFWorkflowNoInputBehaviorGetClipboard",
            "Parameters": {},
        },
        "WFWorkflowOutputContentItemClasses": [],
        "WFWorkflowTypes": ["ActionExtension", "NCWidget"],
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="Build Lektor iOS/iPadOS Shortcut template.")
    parser.add_argument(
        "--output",
        type=Path,
        default=Path(__file__).resolve().parent / "Lektor.shortcut",
        help="Destination path for the generated .shortcut file.",
    )
    parser.add_argument(
        "--quick-fix",
        action="store_true",
        help="Generate the zero-menu 1-tap Lektor Quick Fix shortcut for Action Button / Back Tap.",
    )
    parser.add_argument(
        "--sign",
        action="store_true",
        help="Sign the shortcut via macOS `shortcuts sign --mode anyone` (requires macOS).",
    )
    args = parser.parse_args()

    shortcut_data = build_quick_fix_dict() if args.quick_fix else build_shortcut_dict()
    args.output.parent.mkdir(parents=True, exist_ok=True)

    if not args.sign:
        with args.output.open("wb") as f:
            plistlib.dump(shortcut_data, f, fmt=plistlib.FMT_BINARY)
        print(f"Wrote unsigned template: {args.output} ({args.output.stat().st_size} bytes)")
        return

    with tempfile.TemporaryDirectory() as tmpdir:
        unsigned_path = Path(tmpdir) / "Lektor-unsigned.shortcut"
        with unsigned_path.open("wb") as f:
            plistlib.dump(shortcut_data, f, fmt=plistlib.FMT_BINARY)
        subprocess.run(
            [
                "/usr/bin/shortcuts",
                "sign",
                "--mode",
                "anyone",
                "--input",
                str(unsigned_path),
                "--output",
                str(args.output),
            ],
            check=True,
        )
    print(f"Wrote Apple-signed template: {args.output} ({args.output.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
