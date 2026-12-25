"""D5: Rauch-Tung-Striebel smoother (Kalman forward pass + backward pass) on an angle."""

import random

import pytest

from posecoach.rts import kalman_filter, rts_smooth


def test_a_noiseless_ramp_is_kept_exactly() -> None:
    times = [k * 0.04 for k in range(50)]
    values = [100 + 60 * t for t in times]
    smooth = rts_smooth(times, values, q=100.0, r=1.0)
    for v, s in zip(values, smooth, strict=True):
        # Not 0: the prior on the initial velocity (variance 1e6) pulls by about 1e-4 deg.
        assert s == pytest.approx(v, abs=1e-3)


def test_hidden_samples_stay_hidden() -> None:
    times = [k * 0.04 for k in range(20)]
    values: list[float | None] = [float(k) for k in range(20)]
    values[0] = values[7] = None
    smooth = rts_smooth(times, values, q=100.0, r=1.0)
    assert smooth[0] is None and smooth[7] is None
    assert smooth[8] is not None


def test_noise_is_reduced_and_the_smoother_does_not_lag() -> None:
    rng = random.Random(3)
    times = [k * 0.04 for k in range(400)]
    truth = [100 + 50 * t for t in times]  # 50 deg/s ramp
    noisy = [v + rng.gauss(0, 1.0) for v in truth]
    smooth = rts_smooth(times, noisy, q=50.0, r=1.0)
    forward = kalman_filter(times, noisy, q=50.0, r=1.0)
    inner = range(20, 380)
    err_s = [smooth[i] - truth[i] for i in inner]
    err_f = [forward[i] - truth[i] for i in inner]
    rms = (sum(e * e for e in err_s) / len(err_s)) ** 0.5
    assert rms < 0.6  # noise of 1 deg reduced
    assert abs(sum(err_s) / len(err_s)) < 0.1  # centred: no lag
    assert abs(sum(err_s) / len(err_s)) <= abs(sum(err_f) / len(err_f)) + 0.05
