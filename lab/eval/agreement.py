"""Agreement between annotators (specification, section 7): kappa, ICC, matching."""

from collections.abc import Sequence

from data.annotations import RepAnnotation


def cohen_kappa(a: Sequence[object], b: Sequence[object]) -> float | None:
    """kappa = (p_o - p_e) / (1 - p_e); None when chance agreement is already 1."""
    if len(a) != len(b) or not a:
        raise ValueError("two non-empty lists of the same length are required")
    n = len(a)
    observed = sum(x == y for x, y in zip(a, b, strict=True)) / n
    chance = sum((a.count(label) / n) * (b.count(label) / n) for label in set(a) | set(b))
    if chance == 1:
        return None
    return (observed - chance) / (1 - chance)


def icc(ratings: Sequence[Sequence[float]], kind: str = "2,1") -> float:
    """Intraclass correlation of a targets x raters table (Shrout and Fleiss, 1979).

    "2,1": raters drawn at random, one rating; "3,1": the raters are the only ones of
    interest. Needs complete data.
    """
    n, k = len(ratings), len(ratings[0])
    if n < 2 or k < 2 or any(len(row) != k for row in ratings):
        raise ValueError("a complete table of at least 2 targets and 2 raters is required")
    grand = sum(sum(row) for row in ratings) / (n * k)
    row_means = [sum(row) / k for row in ratings]
    col_means = [sum(row[j] for row in ratings) / n for j in range(k)]
    ss_rows = k * sum((m - grand) ** 2 for m in row_means)
    ss_cols = n * sum((m - grand) ** 2 for m in col_means)
    ss_total = sum((x - grand) ** 2 for row in ratings for x in row)
    msr = ss_rows / (n - 1)
    msc = ss_cols / (k - 1)
    mse = (ss_total - ss_rows - ss_cols) / ((n - 1) * (k - 1))
    if kind == "3,1":
        return (msr - mse) / (msr + (k - 1) * mse)
    if kind == "2,1":
        return (msr - mse) / (msr + (k - 1) * mse + k * (msc - mse) / n)
    raise ValueError(f"unknown ICC kind: {kind}")


def _iou(a: RepAnnotation, b: RepAnnotation) -> float:
    inter = max(0, min(a.end_t, b.end_t) - max(a.start_t, b.start_t))
    union = (a.end_t - a.start_t) + (b.end_t - b.start_t) - inter
    return inter / union


def match_reps(
    a: Sequence[RepAnnotation], b: Sequence[RepAnnotation], min_iou: float = 0.5
) -> list[tuple[RepAnnotation, RepAnnotation]]:
    """Pair the repetitions of two annotators by overlap, best pairs first, once each."""
    candidates = sorted(
        ((_iou(x, y), i, j) for i, x in enumerate(a) for j, y in enumerate(b)), reverse=True
    )
    used_a: set[int] = set()
    used_b: set[int] = set()
    pairs = []
    for score, i, j in candidates:
        if score >= min_iou and i not in used_a and j not in used_b:
            used_a.add(i)
            used_b.add(j)
            pairs.append((i, j))
    return [(a[i], b[j]) for i, j in sorted(pairs)]
