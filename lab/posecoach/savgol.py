"""D4: Savitzky-Golay smoothing and derivative, on the real timestamps.

At each sample, a polynomial of degree 2 is fitted by least squares to the `window` nearest
visible samples (centred when possible), and evaluated with its slope at that sample. On a
regular grid this is exactly the Savitzky-Golay filter (1964); on the iPhone's irregular
timestamps (about 25 images/s, jittery) it stays exact for any parabola. A missing value
(None) stays None and is skipped by its neighbours' fits.

The fit uses t - t_i as the variable, so the value is the constant term and the slope the
linear term. Concept: docs/concepts/20-savitzky-golay.md. Mirror: app/lib/core/savgol.dart.
"""

ORDER = 2


def _solve3(m: list[list[float]], b: list[float]) -> list[float] | None:
    """Gaussian elimination with partial pivoting on a 3 x 3 system."""
    a = [row[:] + [b[i]] for i, row in enumerate(m)]
    for col in range(3):
        pivot = max(range(col, 3), key=lambda r: abs(a[r][col]))
        if abs(a[pivot][col]) < 1e-12:
            return None
        a[col], a[pivot] = a[pivot], a[col]
        for r in range(col + 1, 3):
            f = a[r][col] / a[col][col]
            for c in range(col, 4):
                a[r][c] -= f * a[col][c]
    x = [0.0, 0.0, 0.0]
    for r in (2, 1, 0):
        x[r] = (a[r][3] - sum(a[r][c] * x[c] for c in range(r + 1, 3))) / a[r][r]
    return x


def savgol(
    times: list[float], values: list[float | None], window: int
) -> tuple[list[float | None], list[float | None]]:
    """Smoothed values and slopes (units per second) at every sample; None where missing."""
    seen = [i for i, v in enumerate(values) if v is not None]
    smooth: list[float | None] = [None] * len(values)
    slope: list[float | None] = [None] * len(values)
    if len(seen) < max(window, ORDER + 1):
        return smooth, slope
    half = window // 2
    for k, i in enumerate(seen):
        start = min(max(0, k - half), len(seen) - window)
        neighbours = seen[start : start + window]
        sums = [0.0] * 5
        rhs = [0.0] * 3
        for j in neighbours:
            d = times[j] - times[i]
            v = values[j]
            assert v is not None
            p = 1.0
            for n in range(5):
                sums[n] += p
                if n < 3:
                    rhs[n] += p * v
                p *= d
        m = [[sums[r + c] for c in range(3)] for r in range(3)]
        coef = _solve3(m, rhs)
        if coef is not None:
            smooth[i], slope[i] = coef[0], coef[1]
    return smooth, slope
