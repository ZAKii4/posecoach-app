from eval.eval_fall import summarize, wilson


def test_summary_counts_and_interval() -> None:
    detected = {
        "fall": [("fall-01", True), ("fall-02", True), ("fall-03", False)],
        "adl": [("adl-01", False), ("adl-02", True)],
    }
    s = summarize(detected)
    assert (s["sensitivity"]["good"], s["sensitivity"]["total"]) == (2, 3)
    assert (s["specificity"]["good"], s["specificity"]["total"]) == (1, 2)
    assert s["sensitivity"]["errors"] == ["fall-03"]
    assert s["specificity"]["errors"] == ["adl-02"]
    low, high = s["sensitivity"]["ci95"]
    assert (low, high) == wilson(2, 3) and low < 2 / 3 < high
