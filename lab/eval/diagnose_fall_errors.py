"""A2: why does the fall detector fail on 9 URFD clips? Kinematic curves of each error.

For every clip: hip descent speed (torso lengths/s, the impact trigger), trunk angle from
vertical (lying when above 90 - trunk_horizontal_max), skeleton bounding box width/height,
hip height above the lowest visible point (torso lengths), mean visibility, and the detector
state. The 7 false alarms (ADL) and the 2 missed falls, plus one correct clip of each kind.

Run: PYTHONPATH=lab uv run python lab/eval/diagnose_fall_errors.py
Output: docs/figures/urfd_false_alarms.png, docs/figures/urfd_missed_falls.png, and a table.
"""

import sys
from pathlib import Path
from typing import Any

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt

from eval.eval_fall import DATA, evaluate, summarize
from posecoach import core
from posecoach.core import PoseFrame, load_thresholds
from posecoach.fall import FallDetector
from posecoach.features import trunk_angle

ROOT = Path(__file__).resolve().parents[2]
STATE_LEVEL = {"normal": 0, "cancelled": 0, "impact": 1, "confirming": 2, "alert": 3}


class TracingDetector(FallDetector):
    """The real detector, recording the values its state machine receives."""

    def reset(self) -> None:
        super().reset()
        self.trace: list[dict[str, Any]] = []

    def _step(self, t, vy, hip, lying, upright) -> None:  # noqa: ANN001
        super()._step(t, vy, hip, lying, upright)
        self.trace.append({"t": t, "vy": vy, "lying": lying, "upright": upright})


def signals(path: Path, config: dict) -> dict[str, list]:
    frames, _ = read(path)
    detector = TracingDetector(config)
    out: dict[str, list] = {k: [] for k in ("t", "vy", "trunk", "aspect", "hip_h", "vis", "state")}
    vmin = config["visibility_min"]
    for frame in frames:
        state = detector.process(frame)
        pts = _pixels(frame, vmin)
        torso = core.torso_points(pts.get)
        t = (frame.t - frames[0].t) / 1e6
        out["t"].append(t)
        out["state"].append(STATE_LEVEL[state.value])
        out["vis"].append(sum(p.v for p in frame.landmarks) / len(frame.landmarks))
        traced = (
            detector.trace[-1] if detector.trace and detector.trace[-1]["t"] == frame.t else None
        )
        out["vy"].append(None if traced is None else traced["vy"])
        if torso is None or not pts:
            for k in ("trunk", "aspect", "hip_h"):
                out[k].append(None)
            continue
        hip, shoulder = torso
        xs, ys = [p[0] for p in pts.values()], [p[1] for p in pts.values()]
        out["trunk"].append(trunk_angle(hip, shoulder))
        out["aspect"].append((max(xs) - min(xs)) / max(1e-9, max(ys) - min(ys)))
        # Divided by the recent longest torso, like the detector: a torso seen end-on is short.
        scale = detector._scale()
        out["hip_h"].append((max(ys) - hip[1]) / scale if scale else None)
    return out


def read(path: Path) -> tuple[list[PoseFrame], dict]:
    from posecoach.recording import read_recording

    return read_recording(path)


def _pixels(frame: PoseFrame, vmin: float) -> dict[int, tuple[float, float]]:
    return {
        i: (p.x * frame.width, p.y * frame.height)
        for i, p in enumerate(frame.landmarks)
        if p.v >= vmin
    }


def plot(clips: list[str], config: dict, title: str, out: Path) -> None:
    rows = (
        ("vy", "vitesse de descente\n(troncs/s)", config["fall"]["hip_vy_min"]),
        ("trunk", "tronc / verticale (°)", 90 - config["fall"]["trunk_horizontal_max"]),
        ("aspect", "boîte largeur/hauteur", config["fall"]["bbox_aspect_min"]),
        ("hip_h", "hauteur de la hanche\n(troncs)", None),
        ("state", "état\n0 normal 1 impact\n2 confirmation", None),
    )
    fig, axes = plt.subplots(len(rows), len(clips), figsize=(2.6 * len(clips), 9), sharex="col")
    for c, clip in enumerate(clips):
        s = signals(DATA / f"{clip}.csv", config)
        for r, (key, label, threshold) in enumerate(rows):
            ax = axes[r][c]
            pts = [(t, v) for t, v in zip(s["t"], s[key], strict=True) if v is not None]
            if pts:
                ax.plot(*zip(*pts, strict=True), lw=1, color="#1f6fb4")
            if threshold is not None:
                ax.axhline(threshold, color="#c0392b", ls="--", lw=0.8)
            if c == 0:
                ax.set_ylabel(label, fontsize=8)
            ax.tick_params(labelsize=7)
        axes[0][c].set_title(clip, fontsize=9)
        axes[-1][c].set_xlabel("temps (s)", fontsize=8)
    fig.suptitle(title, fontsize=11)
    fig.tight_layout()
    fig.savefig(out, dpi=130)


def describe(clip: str, config: dict) -> dict[str, Any]:
    """Numbers that explain the outcome of one clip."""
    s = signals(DATA / f"{clip}.csv", config)
    vys = [v for v in s["vy"] if v is not None]
    first_impact = next((t for t, st in zip(s["t"], s["state"], strict=True) if st >= 1), None)
    confirming = next((t for t, st in zip(s["t"], s["state"], strict=True) if st >= 2), None)
    hip = [h for h in s["hip_h"] if h is not None]
    trunk = [a for a in s["trunk"] if a is not None]
    return {
        "clip": clip,
        "duration_s": round(s["t"][-1], 1),
        "max_vy": round(max(vys), 2) if vys else None,
        "impact_at_s": first_impact,
        "confirming_at_s": confirming,
        "max_trunk_deg": round(max(trunk), 0) if trunk else None,
        "final_hip_h": round(hip[-1], 2) if hip else None,
        "min_hip_h": round(min(hip), 2) if hip else None,
        "start_hip_h": round(hip[0], 2) if hip else None,
        "mean_vis": round(sum(s["vis"]) / len(s["vis"]), 2),
    }


def main() -> int:
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    summary = summarize(evaluate(DATA, config)["detected"])
    false_alarms = summary["specificity"]["errors"]
    missed = summary["sensitivity"]["errors"]
    good_adl = next(n for n, p in evaluate(DATA, config)["detected"]["adl"] if not p)
    good_fall = next(n for n, p in evaluate(DATA, config)["detected"]["fall"] if p)
    plot(
        false_alarms + [good_adl],
        config,
        "URFD : fausses alertes (dernière colonne : ADL juste)",
        ROOT / "docs" / "figures" / "urfd_false_alarms.png",
    )
    plot(
        missed + [good_fall],
        config,
        "URFD : chutes manquées (dernière colonne : chute détectée)",
        ROOT / "docs" / "figures" / "urfd_missed_falls.png",
    )
    keys = (
        "clip",
        "duration_s",
        "max_vy",
        "impact_at_s",
        "confirming_at_s",
        "max_trunk_deg",
        "start_hip_h",
        "min_hip_h",
        "final_hip_h",
        "mean_vis",
    )
    print(" | ".join(keys))
    for clip in false_alarms + [good_adl] + missed + [good_fall]:
        d = describe(clip, config)
        print(
            " | ".join(
                "-" if d[k] is None else str(round(d[k], 2) if isinstance(d[k], float) else d[k])
                for k in keys
            )
        )
    print("figures: docs/figures/urfd_false_alarms.png, docs/figures/urfd_missed_falls.png")
    return 0


if __name__ == "__main__":
    sys.exit(main())
