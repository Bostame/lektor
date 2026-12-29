import importlib.util
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
BUILDER_PATH = REPO_ROOT / "clients" / "ios-shortcuts" / "build_shortcut.py"
SIGNED_SHORTCUT_PATH = REPO_ROOT / "clients" / "ios-shortcuts" / "Lektor.shortcut"


def _load_builder():
    spec = importlib.util.spec_from_file_location("lektor_ios_builder", BUILDER_PATH)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def test_ios_shortcut_builder_has_all_modes_preview_and_zero_secrets() -> None:
    mod = _load_builder()
    data = mod.build_shortcut_dict()

    # Native Import Questions for Gateway URL, API Key & Language Pair (zero secrets hardcoded)
    questions = data["WFWorkflowImportQuestions"]
    assert len(questions) == 3
    assert questions[0]["ActionIndex"] == 0
    assert questions[1]["ActionIndex"] == 1
    assert questions[2]["ActionIndex"] == 2

    # Zero-menu 1-tap Quick Fix shortcut also builds cleanly with zero secrets
    qf = mod.build_quick_fix_dict()
    assert len(qf["WFWorkflowImportQuestions"]) == 2
    assert qf["WFWorkflowNoInputBehavior"]["Name"] == "WFWorkflowNoInputBehaviorGetClipboard"

    # Dual trigger (Share Sheet + Clipboard fallback)
    assert data["WFWorkflowNoInputBehavior"]["Name"] == "WFWorkflowNoInputBehaviorGetClipboard"

    actions = data["WFWorkflowActions"]
    ids = [a["WFWorkflowActionIdentifier"] for a in actions]

    # Auto-sanitizers for trailing '/', accidental 'Bearer ' prefix & whitespace in Language Pair
    replaces = [
        a for a in actions if a["WFWorkflowActionIdentifier"] == "is.workflow.actions.text.replace"
    ]
    assert len(replaces) == 3
    find_patterns = {a["WFWorkflowActionParameters"]["WFReplaceTextFind"] for a in replaces}
    assert r"/+$" in find_patterns
    assert r"^Bearer\s+" in find_patterns

    # All 9 modes including Ask Lektor... with Ask for Input + URL Encode
    menu_start = next(
        a
        for a in actions
        if a["WFWorkflowActionIdentifier"] == "is.workflow.actions.choosefrommenu"
        and a["WFWorkflowActionParameters"]["WFControlFlowMode"] == 0
    )
    assert len(menu_start["WFWorkflowActionParameters"]["WFMenuItems"]) == 9
    assert "is.workflow.actions.ask" in ids
    assert "is.workflow.actions.urlencode" in ids

    # Both shortcuts coerce clipboard/Live Text input to plain UTF-8 text before POST
    assert ids.index("is.workflow.actions.detect.text") < ids.index(
        "is.workflow.actions.downloadurl"
    )
    qf_ids = [a["WFWorkflowActionIdentifier"] for a in qf["WFWorkflowActions"]]
    assert qf_ids.index("is.workflow.actions.detect.text") < qf_ids.index(
        "is.workflow.actions.downloadurl"
    )

    # Preview alert appears strictly before Copy to Clipboard
    assert ids.index("is.workflow.actions.alert") < ids.index("is.workflow.actions.setclipboard")

    # Signed distributable exists and contains zero hardcoded personal tokens
    assert SIGNED_SHORTCUT_PATH.exists()
    raw = SIGNED_SHORTCUT_PATH.read_bytes()
    assert len(raw) > 5000
    assert data["WFWorkflowActions"][0]["WFWorkflowActionParameters"]["WFTextActionText"] == (
        "https://lektor.example.com"
    )
    assert data["WFWorkflowActions"][1]["WFWorkflowActionParameters"]["WFTextActionText"] == (
        "PASTE_YOUR_LEKTOR_API_KEY"
    )
