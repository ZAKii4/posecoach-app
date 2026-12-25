/// Lot 2, F6: replay of the best and the worst repetition after the session.
///
/// The images of each repetition are kept in memory during the session only (never written).
/// Best = the clean repetition with the highest regularity score (V3), else the widest range (F2).
/// Worst = an uncounted attempt first, then the most errors (ties: the first one); if every
/// repetition is clean, the least regular one. While the worst is replayed, the best is drawn
/// over it as a ghost at the same phase (V4 normalization), so the difference shows.
library;

import '../coaching/rep_counter.dart';
import '../core/features.dart';
import '../core/ghost.dart';
import '../core/model.dart';
import '../core/thresholds.dart';
import 'session_controller.dart';

const _reviewJoint = {'squat': 'knee', 'dips': 'elbow', 'jump_squat': 'knee'};

class ReviewClip {
  const ReviewClip(this.index, this.rep, this.frames);

  /// Position in the session's attempts (0-based).
  final int index;
  final SessionRep rep;
  final List<PoseFrame> frames;
}

class SessionReview {
  const SessionReview(this.best, this.worst, [this.all = const []]);

  final ReviewClip? best, worst;

  /// Every attempt with enough buffered images, for the rep-by-rep timeline.
  final List<ReviewClip> all;

  /// The clip of attempt [index] (0-based); null if its images were not kept.
  ReviewClip? clipFor(int index) {
    for (final c in all) {
      if (c.index == index) return c;
    }
    return null;
  }

  static SessionReview choose(
    List<SessionRep> reps,
    List<List<PoseFrame>> frames,
  ) {
    final clips = [
      for (var i = 0; i < reps.length; i++)
        if (i < frames.length && frames[i].length >= 2)
          ReviewClip(i, reps[i], frames[i]),
    ];
    final clean = clips.where((c) => c.rep.clean).toList();
    ReviewClip? best;
    for (final c in clean) {
      if (best == null || _better(c.rep, best.rep)) best = c;
    }
    ReviewClip? worst;
    for (final c in clips.where((c) => !c.rep.clean)) {
      if (worst == null || _badness(c.rep) > _badness(worst.rep)) worst = c;
    }
    if (worst == null) {
      for (final c in clean) {
        final q = c.rep.quality?.score;
        if (c == best || q == null) continue;
        if (worst == null || q < worst.rep.quality!.score) worst = c;
      }
    }
    return SessionReview(best, worst, clips);
  }

  static bool _better(SessionRep a, SessionRep b) {
    final qa = a.quality?.score, qb = b.quality?.score;
    if (qa != null || qb != null) return (qa ?? -1) > (qb ?? -1);
    return (a.tempo?.rangeDeg ?? -1) > (b.tempo?.rangeDeg ?? -1);
  }

  static int _badness(SessionRep r) => (r.counted ? 0 : 100) + r.errors.length;
}

/// For each image of [clip], the index of the [reference] image at the same phase (same
/// counting angle, same side of the bottom), for the side-by-side review; null where the
/// angle is not visible.
List<int?> phaseTrack(
  ReviewClip clip,
  ReviewClip reference,
  Thresholds thresholds,
  String exercise,
) {
  final joint = _reviewJoint[exercise];
  if (joint == null) return [for (final _ in clip.frames) null];
  final vmin = thresholds.visibilityMin;
  final extractor = FeatureExtractor(vmin);
  final samples = <GhostSample>[
    for (var j = 0; j < reference.frames.length; j++)
      if (countingAngle(extractor.process(reference.frames[j]), joint)
          case final a?)
        GhostSample(a, [(j.toDouble(), 0.0)]),
  ];
  final own = FeatureExtractor(vmin);
  final angles = [
    for (final f in clip.frames) countingAngle(own.process(f), joint),
  ];
  var low = -1;
  for (var i = 0; i < angles.length; i++) {
    final a = angles[i];
    if (a != null && (low < 0 || a < angles[low]!)) low = i;
  }
  return [
    for (var i = 0; i < clip.frames.length; i++)
      if (angles[i] case final a?)
        pick(
          samples,
          a,
          i < low
              ? RepState.descending
              : i == low
              ? RepState.bottom
              : RepState.ascending,
        )?.first?.$1.round()
      else
        null,
  ];
}

/// For each image of [clip], the [reference] skeleton at the same phase placed on the person,
/// as fractions of the image; null where the torso or the counting angle is not visible.
List<List<Pt?>?> ghostTrack(
  ReviewClip clip,
  ReviewClip reference,
  Thresholds thresholds,
  String exercise,
) {
  final joint = _reviewJoint[exercise];
  if (joint == null) return [for (final _ in clip.frames) null];
  final vmin = thresholds.visibilityMin;
  final extractor = FeatureExtractor(vmin);
  final samples = <GhostSample>[
    for (final f in reference.frames)
      if ((normalize(f, vmin), countingAngle(extractor.process(f), joint))
          case (final n?, final a?))
        GhostSample(a, n.points),
  ];
  final own = FeatureExtractor(vmin);
  final angles = [
    for (final f in clip.frames) countingAngle(own.process(f), joint),
  ];
  var low = -1;
  for (var i = 0; i < angles.length; i++) {
    final a = angles[i];
    if (a != null && (low < 0 || a < angles[low]!)) low = i;
  }
  return [
    for (var i = 0; i < clip.frames.length; i++)
      if ((normalize(clip.frames[i], vmin), angles[i]) case (
        final n?,
        final a?,
      ))
        switch (pick(
          samples,
          a,
          i < low
              ? RepState.descending
              : i == low
              ? RepState.bottom
              : RepState.ascending,
        )) {
          final points? => [
            for (final p in place(points, n.origin, n.scale))
              p == null
                  ? null
                  : (p.$1 / clip.frames[i].width, p.$2 / clip.frames[i].height),
          ],
          null => null,
        }
      else
        null,
  ];
}
