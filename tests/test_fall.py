"""Two-phase fall detector (specification, M10), on synthetic skeletons."""

from pathlib import Path

from posecoach.core import Landmark, PoseFrame, load_thresholds
from posecoach.fall import FallDetector, FallState

THRESHOLDS = load_thresholds(Path("config/thresholds.json"))
STEP = 100_000  # 10 images per second


def standing(t: int, hip_y: float = 500) -> PoseFrame:
    return body(t, hip=(500, hip_y), shoulder=(500, hip_y - 100), foot=(500, hip_y + 150))


def lying(t: int, x: float = 500) -> PoseFrame:
    return body(t, hip=(x, 800), shoulder=(x - 100, 800), foot=(x + 150, 800))


def body(t: int, hip: tuple, shoulder: tuple, foot: tuple) -> PoseFrame:
    points = [Landmark(0.0, 0.0, 0.0, 0.0)] * 33
    for indices, (x, y) in (((11, 12), shoulder), ((23, 24), hip), ((27, 28), foot)):
        for side, index in enumerate(indices):
            points[index] = Landmark((x + 20 * side) / 1000, (y + 5 * side) / 1000, 0.0, 1.0)
    return PoseFrame(t, tuple(points), 1000, 1000)


def run(frames: list[PoseFrame]) -> list[FallState]:
    detector = FallDetector(THRESHOLDS)
    return [detector.process(frame) for frame in frames]


def sequence(*parts: list) -> list[PoseFrame]:
    """Each part is a list of builders; time advances by one step per image."""
    builders = [build for part in parts for build in part]
    return [build(i * STEP) for i, build in enumerate(builders)]


STAND = [standing] * 10
FALL = [lambda t: standing(t, 650), lying]


def test_standing_stays_normal() -> None:
    assert set(run(sequence(STAND, STAND))) == {FallState.NORMAL}


def test_fall_then_stillness_raises_the_alert_once() -> None:
    states = run(sequence(STAND, FALL, [lying] * 60))
    assert FallState.CONFIRMING in states
    assert states[-1] == FallState.ALERT
    first_alert = states.index(FallState.ALERT)
    assert first_alert >= 10 + 2 + 50  # 5 s on the floor


def test_getting_up_cancels() -> None:
    states = run(sequence(STAND, FALL, [lying] * 10, STAND))
    assert FallState.CANCELLED in states
    assert FallState.ALERT not in states
    assert states[-1] == FallState.NORMAL


def test_lying_down_slowly_is_not_a_fall() -> None:
    slow = [lambda t, i=i: standing(t, 500 + 10 * i) for i in range(30)]
    assert set(run(sequence(STAND, slow, [lying_at(800)] * 60))) == {FallState.NORMAL}


def lying_at(y: float):
    def build(t: int) -> PoseFrame:
        return body(t, hip=(500, y), shoulder=(400, y), foot=(650, y))

    return build


def test_moving_on_the_floor_delays_the_alert() -> None:
    moving = [lambda t, i=i: lying(t, 500 + 40 * (i % 2)) for i in range(60)]
    assert FallState.ALERT not in run(sequence(STAND, FALL, moving))


def test_reset_forgets_the_fall() -> None:
    detector = FallDetector(THRESHOLDS)
    for frame in sequence(STAND, FALL):
        detector.process(frame)
    detector.reset()
    assert detector.process(standing(5_000_000)) == FallState.NORMAL


def test_a_foreshortened_torso_does_not_inflate_the_speed() -> None:
    def crawling(t: int, y: float) -> PoseFrame:
        # Head towards the camera: the torso looks 20 px long instead of 100.
        return body(t, hip=(500, y), shoulder=(500, y - 20), foot=(500, y + 30))

    slow = [lambda t, i=i: crawling(t, 500 + 6 * i) for i in range(30)]
    assert set(run(sequence(STAND, slow))) == {FallState.NORMAL}


def lost(detector: FallDetector, start: int, seconds: float) -> FallState:
    state = detector.state
    for i in range(int(seconds * 10) + 1):
        state = detector.tick(start + i * STEP)
    return state


def after(frames: list[PoseFrame]) -> FallDetector:
    detector = FallDetector(THRESHOLDS)
    for frame in frames:
        detector.process(frame)
    return detector


def test_skeleton_lost_after_impact_raises_the_alert_later() -> None:
    frames = sequence(STAND, FALL)
    end = frames[-1].t
    assert lost(after(frames), end + STEP, 8) == FallState.CONFIRMING
    assert lost(after(frames), end + STEP, 11) == FallState.ALERT


def test_skeleton_lost_without_impact_is_ignored() -> None:
    frames = sequence(STAND)
    assert lost(after(frames), frames[-1].t + STEP, 30) == FallState.NORMAL


def test_keypoint_jitter_does_not_prevent_the_alert() -> None:
    # +/- 4 px on a 100 px torso, as MediaPipe does on a person lying still.
    jitter = [lambda t, i=i: lying(t, 500 + (-4, 3, 0, 4, -3)[i % 5]) for i in range(80)]
    assert run(sequence(STAND, FALL, jitter))[-1] == FallState.ALERT


def test_a_long_gap_without_pose_is_not_a_descent() -> None:
    """The gap limit is a threshold of the file (fall.gap_factor), not a constant."""
    frames = [standing(0), standing(1_000_000, 650)]  # 1.5 torsos/s, but over a 1 s gap

    def states(gap_factor: float) -> list[FallState]:
        config = THRESHOLDS | {"fall": THRESHOLDS["fall"] | {"gap_factor": gap_factor}}
        detector = FallDetector(config)
        return [detector.process(frame) for frame in frames]

    assert states(2.0)[-1] == FallState.NORMAL  # gap 1 s > 2 x 0.4 s
    assert states(100.0)[-1] == FallState.IMPACT


def fall_with_hidden_descent(gap_steps: int, end) -> FallDetector:
    """Standing, then no usable skeleton for `gap_steps` images, then `end` for 1 s."""
    detector = FallDetector(THRESHOLDS)
    for i in range(10):
        detector.process(standing(i * STEP))
    for i in range(10, 10 + gap_steps):
        detector.tick(i * STEP)
    for i in range(10 + gap_steps, 20 + gap_steps):
        detector.process(end(i * STEP))
    return detector


def test_a_fall_whose_descent_was_not_seen_is_detected() -> None:
    # The pose model often loses a falling person: standing, nothing for 1 s, on the floor.
    assert fall_with_hidden_descent(10, lying).state == FallState.CONFIRMING


def test_a_hidden_fall_ends_in_an_alert() -> None:
    detector = fall_with_hidden_descent(10, lying)
    states = [detector.process(lying(i * STEP)) for i in range(30, 90)]
    assert states[-1] == FallState.ALERT


def test_a_gap_while_standing_is_not_a_fall() -> None:
    assert fall_with_hidden_descent(10, standing).state == FallState.NORMAL


def test_squatting_during_a_gap_is_not_a_fall() -> None:
    low = lambda t: standing(t, 600)  # noqa: E731 - hips one torso lower, trunk still upright
    assert fall_with_hidden_descent(10, low).state == FallState.NORMAL


def test_lying_long_after_the_gap_is_not_a_fall() -> None:
    # 3 s without a skeleton: enough time to lie down calmly (fall.hidden_max_s).
    assert fall_with_hidden_descent(30, lying).state == FallState.NORMAL
