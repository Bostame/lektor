from lektor_gateway.services.diff_engine import compute_word_diff


def test_identical_text_returns_single_equal_op() -> None:
    ops = compute_word_diff("Hello world.", "Hello world.")
    assert len(ops) == 1
    assert ops[0].op == "equal"
    assert ops[0].text == "Hello world."


def test_word_replacement_produces_delete_and_insert() -> None:
    ops = compute_word_diff("I buyed milk.", "I bought milk.")
    assert [(o.op, o.text) for o in ops] == [
        ("equal", "I "),
        ("delete", "buyed"),
        ("insert", "bought"),
        ("equal", " milk."),
    ]


def test_german_umlauts_and_punctuation_diff() -> None:
    ops = compute_word_diff("Ich habe ein groses Haus", "Ich habe ein großes Haus.")
    reconstructed_new = "".join(o.text for o in ops if o.op in ("equal", "insert"))
    reconstructed_old = "".join(o.text for o in ops if o.op in ("equal", "delete"))
    assert reconstructed_old == "Ich habe ein groses Haus"
    assert reconstructed_new == "Ich habe ein großes Haus."
