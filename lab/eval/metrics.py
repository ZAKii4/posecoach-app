"""Counting metrics (F3) and a bootstrap that resamples people, not series.

Series of one person are not independent: resampling series would give intervals that are
too narrow. A pair is (predicted count, true count).
"""

import random
from collections.abc import Callable, Sequence

Pair = tuple[int, int]


def _check(pairs: Sequence[Pair]) -> None:
    if any(true <= 0 for _, true in pairs):
        raise ValueError("every series needs a true count above zero")
    if not pairs:
        raise ValueError("no series")


def normalized_mae(pairs: Sequence[Pair]) -> float:
    """Mean of |predicted - true| / true. Target: below 0.10."""
    _check(pairs)
    return sum(abs(pred - true) / true for pred, true in pairs) / len(pairs)


def off_by_one(pairs: Sequence[Pair]) -> float:
    """Share of series counted within one repetition. Target: above 0.80."""
    _check(pairs)
    return sum(abs(pred - true) <= 1 for pred, true in pairs) / len(pairs)


def bootstrap_by_person(
    by_person: dict[str, list[Pair]],
    statistic: Callable[[Sequence[Pair]], float],
    n: int = 2000,
    seed: int = 0,
    level: float = 0.95,
) -> tuple[float, float]:
    """Percentile interval of `statistic`, resampling the people with replacement."""
    people = sorted(by_person)
    rng = random.Random(seed)
    values = []
    for _ in range(n):
        chosen = [rng.choice(people) for _ in people]
        values.append(statistic([pair for person in chosen for pair in by_person[person]]))
    values.sort()
    tail = (1 - level) / 2
    return values[int(tail * (n - 1))], values[int((1 - tail) * (n - 1))]
