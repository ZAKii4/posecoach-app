"""D5: offline smoothing without lag, Rauch-Tung-Striebel (1965), for the bilan.

State x = [angle, angular velocity], constant-velocity model with white acceleration of
spectral density q (deg^2/s^3), measurement noise variance r (deg^2), real timestamps:

    F = [[1, dt], [0, 1]]      Q = q [[dt^3/3, dt^2/2], [dt^2/2, dt]]      H = [1, 0]

Forward pass: the Kalman filter (causal, so late on a movement). Backward pass, from the last
sample to the first:

    C_k = P_k|k F^T P_k+1|k^-1
    x_k|N = x_k|k + C_k (x_k+1|N - x_k+1|k)

Every estimate then uses the past AND the future of the series: no phase lag, which a live
filter cannot have. Only possible once the repetition is over (bilan, review).
A hidden sample (None) is predicted through but stays None in the output (never invented).
Concept: docs/concepts/21-lissage-rts.md.
"""

Mat = list[list[float]]
Vec = list[float]


def _passes(
    times: list[float], values: list[float | None], q: float, r: float
) -> tuple[list[Vec], list[Mat], list[Vec], list[Mat], list[Mat]] | None:
    first = next((i for i, v in enumerate(values) if v is not None), None)
    if first is None:
        return None
    x: Vec = [float(values[first]), 0.0]  # type: ignore[arg-type]
    p: Mat = [[r, 0.0], [0.0, 1e6]]
    xs_pred, ps_pred, xs, ps, fs = [], [], [], [], []
    for k in range(first, len(values)):
        dt = times[k] - times[k - 1] if k > first else 0.0
        f = [[1.0, dt], [0.0, 1.0]]
        qm = [[q * dt**3 / 3, q * dt**2 / 2], [q * dt**2 / 2, q * dt]]
        x = [x[0] + dt * x[1], x[1]]
        p = [
            [
                p[0][0] + dt * (p[1][0] + p[0][1]) + dt * dt * p[1][1] + qm[0][0],
                p[0][1] + dt * p[1][1] + qm[0][1],
            ],
            [p[1][0] + dt * p[1][1] + qm[1][0], p[1][1] + qm[1][1]],
        ]
        xs_pred.append(x[:])
        ps_pred.append([row[:] for row in p])
        fs.append(f)
        z = values[k]
        if z is not None:
            s = p[0][0] + r
            k0, k1 = p[0][0] / s, p[1][0] / s
            innovation = z - x[0]
            x = [x[0] + k0 * innovation, x[1] + k1 * innovation]
            p = [
                [(1 - k0) * p[0][0], (1 - k0) * p[0][1]],
                [p[1][0] - k1 * p[0][0], p[1][1] - k1 * p[0][1]],
            ]
        xs.append(x[:])
        ps.append([row[:] for row in p])
    return xs_pred, ps_pred, xs, ps, fs


def kalman_filter(
    times: list[float], values: list[float | None], q: float, r: float
) -> list[float | None]:
    """Forward pass only (what a live filter can do); None where the input is None."""
    out = _passes(times, values, q, r)
    if out is None:
        return [None] * len(values)
    xs = out[2]
    first = len(values) - len(xs)
    return [None if values[i] is None else xs[i - first][0] for i in range(len(values))]


def rts_smooth(
    times: list[float], values: list[float | None], q: float, r: float
) -> list[float | None]:
    """Smoothed angle at every sample (forward + backward); None where the input is None."""
    out = _passes(times, values, q, r)
    if out is None:
        return [None] * len(values)
    xs_pred, ps_pred, xs, ps, fs = out
    n = len(xs)
    smooth = [x[:] for x in xs]
    for k in range(n - 2, -1, -1):
        f, p, pp = fs[k + 1], ps[k], ps_pred[k + 1]
        det = pp[0][0] * pp[1][1] - pp[0][1] * pp[1][0]
        if abs(det) < 1e-18:
            continue
        inv = [[pp[1][1] / det, -pp[0][1] / det], [-pp[1][0] / det, pp[0][0] / det]]
        pf = [  # P_k|k F^T
            [p[0][0] + f[0][1] * p[0][1], p[0][1]],
            [p[1][0] + f[0][1] * p[1][1], p[1][1]],
        ]
        c = [[pf[i][0] * inv[0][j] + pf[i][1] * inv[1][j] for j in range(2)] for i in range(2)]
        d = [smooth[k + 1][0] - xs_pred[k + 1][0], smooth[k + 1][1] - xs_pred[k + 1][1]]
        smooth[k] = [
            xs[k][0] + c[0][0] * d[0] + c[0][1] * d[1],
            xs[k][1] + c[1][0] * d[0] + c[1][1] * d[1],
        ]
    first = len(values) - n
    return [None if values[i] is None else smooth[i - first][0] for i in range(len(values))]
