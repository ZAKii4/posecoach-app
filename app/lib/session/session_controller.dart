/// One coaching session: frames in, repetitions and posture advice out (F3, F4, F7).
///
/// Assembles the modules already tested against Python (features, counter, form checker);
/// the skeleton ([PoseFrame]) is the only input, whether it comes from the camera or a replay.
library;

import '../coaching/anomaly.dart';
import '../coaching/biomech.dart';
import '../coaching/fatigue.dart';
import '../coaching/form_checker.dart';
import '../coaching/jump_height.dart';
import '../coaching/rep_counter.dart';
import '../coaching/rep_quality.dart';
import '../coaching/score.dart';
import '../coaching/tempo.dart';
import '../coaching/trajectory.dart';
import '../core/features.dart';
import '../core/ghost.dart';
import '../core/model.dart';
import '../core/performance.dart';
import '../core/guard.dart';
import '../core/stabilizer.dart';
import '../core/thresholds.dart';
import '../core/view.dart';
import 'review.dart';

/// Lot 1: what the user chose before the session (F3 strict counting, F4 sets and rest).
class WorkoutPlan {
  const WorkoutPlan({
    this.strict = false,
    this.targetReps,
    this.sets = 1,
    this.restS = 0,
  });

  /// From `workout` in thresholds.json: the defaults offered on the home screen.
  factory WorkoutPlan.defaults(Thresholds thresholds, {bool strict = false}) =>
      WorkoutPlan(
        strict: strict,
        targetReps: thresholds.value('workout', 'target_reps').round(),
        sets: thresholds.value('workout', 'sets').round(),
        restS: thresholds.value('workout', 'rest_s').round(),
      );

  /// F3: a repetition counts only if counted and free of posture errors.
  final bool strict;

  /// F4: repetitions per set (null: one open set ended by the user), sets, rest between sets.
  final int? targetReps;
  final int sets, restS;
}

/// Where the user is in the plan.
class SetStatus {
  const SetStatus({
    this.index = 1,
    this.count = 0,
    this.completed = const [],
    this.restRemainingS,
    this.done = false,
  });

  /// 1-based set number, and repetitions credited in it so far.
  final int index, count;

  /// Repetitions credited in each finished set.
  final List<int> completed;

  /// Seconds of rest left; null when not resting.
  final double? restRemainingS;

  /// True once the last set is finished: nothing more is counted.
  final bool done;
}

/// What the screen shows after one image.
class SessionUpdate {
  const SessionUpdate(
    this.count,
    this.rep,
    this.state,
    this.posed, {
    this.detectedView,
    this.ghost,
    this.set = const SetStatus(),
    this.trail,
    this.performance = Performance.normal,
    this.fps,
    this.features,
    this.smoothFrame,
    this.obliqueView = false,
  });

  /// M10 + D2: enough images seen but the view is neither profile nor face: the phone is at
  /// an angle, where the 2D angle misjudges depth (docs/concepts/22-reconstruction-3d-taylor.md).
  final bool obliqueView;

  /// B1: features and stabilized skeleton of this image, for the augmented overlay.
  final Features? features;
  final PoseFrame? smoothFrame;

  /// F8: whether posture advice (and counting) can be trusted at the current image rate.
  final Performance performance;
  final double? fps;

  /// F5: shoulder path of the last repetition, anchored on the current ankles, as fractions
  /// of the image; null before the first measured path or when the ankles are hidden.
  final List<(double, double)>? trail;

  /// Repetitions credited so far, over all sets (strict mode: clean ones only).
  final int count;

  /// F4: set number, rest and end of the workout.
  final SetStatus set;

  /// Set only on the image where an attempt ends: counted or not, with its error codes.
  final SessionRep? rep;
  final RepState state;

  /// False when no skeleton was found in this image.
  final bool posed;

  /// "profil", "face" or null (V1): what the skeleton looks like, whatever the user chose.
  final String? detectedView;

  /// V4: the best clean repetition at the same phase, placed on this person, as fractions of
  /// the image (like landmarks). Null until a clean repetition exists.
  final List<Pt?>? ghost;
}

class SessionRep {
  const SessionRep(
    this.index,
    this.counted,
    this.errors,
    this.startT,
    this.endT, [
    this.fatigue,
    this.jump,
    this.quality,
    this.tempo,
    this.paths,
    this.formChecked = true,
    this.score,
    this.anomaly,
  ]);

  /// R1 (D6): Mahalanobis outlier score against earlier clean reps in the session.
  final AnomalyResult? anomaly;

  /// A5: composite score (0-100) and its sub-scores.
  final RepScore? score;

  /// F8: false when the phone was too slow and the posture rules were switched off.
  final bool formChecked;

  final int index, startT, endT;
  final bool counted;

  /// Velocity loss of this repetition; null when it could not be measured.
  final FatigueUpdate? fatigue;

  /// Flight time and height of a jump squat; null for other exercises or without flight.
  final JumpResult? jump;

  /// Regularity against the earlier repetitions; null for the first ones (no reference yet).
  final RepQuality? quality;

  /// F2: phases and range of motion; null without two visible samples.
  final RepTempo? tempo;

  /// F5: shoulder and hip paths (torso lengths, relative to the ankles).
  final RepPaths? paths;

  /// Counter and posture codes, without duplicates, in a stable order.
  final List<String> errors;

  /// Counted by the counter and free of posture errors (what strict mode credits).
  bool get clean => counted && errors.isEmpty;
}

/// The bilan shown at the end of the session (F7).
class SessionSummary {
  const SessionSummary({
    required this.exercise,
    required this.counted,
    required this.attempts,
    required this.errorCounts,
    required this.seconds,
    this.maxLossPct = 0,
    this.fatigueAlerts = 0,
    this.bestJumpM,
    this.meanRegularity,
    this.meanTempo,
    this.strict = false,
    this.targetReps,
    this.setCounts = const [],
    this.bestStreak = 0,
    this.meanShoulderRatio,
    this.uncheckedReps = 0,
    this.meanScore,
    this.atypicalReps = 0,
    this.view,
  });

  /// R5: camera view of the session ("profil" or "face"): which posture rules could run.
  final String? view;

  /// R1 (D6): number of counted reps flagged atypical by Mahalanobis distance.
  final int atypicalReps;

  /// A5: mean of each sub-score and of the total over the counted repetitions.
  final RepScore? meanScore;

  final String exercise;
  final int counted, attempts;

  /// How many attempts carried each error code.
  final Map<String, int> errorCounts;
  final double seconds;

  /// Largest velocity loss of the session (%), and repetitions at or above the alert threshold.
  final double maxLossPct;
  final int fatigueAlerts;

  /// Highest estimated jump of the session in metres (jump squat only).
  final double? bestJumpM;

  /// Mean regularity score (0-100) of the scored repetitions; null if none was scored.
  final double? meanRegularity;

  /// F2: mean phases and range of the counted repetitions; null if none was measured.
  final RepTempo? meanTempo;

  /// F3: whether [counted] holds clean repetitions only.
  final bool strict;

  /// F4: target per set, repetitions of each finished set, longest run of sets at target.
  final int? targetReps;
  final List<int> setCounts;
  final int bestStreak;

  /// F5: mean horizontal / vertical travel of the shoulders over counted repetitions.
  final double? meanShoulderRatio;

  /// F8: attempts whose posture was not checked because the phone was too slow.
  final int uncheckedReps;

  /// The error that occurred most often, or null if there was none (ties: first seen).
  String? get mainError {
    String? best;
    for (final e in errorCounts.entries) {
      if (best == null || e.value > errorCounts[best]!) best = e.key;
    }
    return best;
  }
}

class SessionController {
  SessionController(
    this.thresholds, {
    required this.exercise,
    required this.view,
    this.plan = const WorkoutPlan(),
  }) : _extractor = FeatureExtractor(thresholds.visibilityMin),
       _guard = SkeletonGuard(thresholds),
       _stabilizer = Stabilizer(thresholds),
       _counter = RepCounter(thresholds),
       _form = FormChecker(thresholds, view),
       _fatigue = FatigueMonitor(thresholds),
       _viewer = ViewDetector(thresholds),
       _quality = RepQualityMonitor(thresholds),
       _anomaly = AnomalyDetector(thresholds),
       _performance = PerformanceMonitor(thresholds);

  final Thresholds thresholds;
  final String exercise;

  /// "profil" or "face": decides which posture rules apply.
  final String view;
  final WorkoutPlan plan;

  int _set = 1, _setCount = 0, _total = 0, _streak = 0, _bestStreak = 0;
  final _setCounts = <int>[];
  int? _restUntil;
  bool _done = false;
  RepPath? _lastPath;

  /// Measures the scale again, from here on. The torso length is the longest seen, in
  /// pixels: a person who came close to put the phone down would otherwise look small, and
  /// their jumps too low, for the whole session. To call when the person is in place, and
  /// when the camera or the size of the images changed.
  void rescale() {
    _extractor.reset();
    _guard.reset(); // its bone lengths are in torso lengths too
    _counter.rescale();
    _lastPath = null;
  }

  /// The last shoulder path drawn on the current ankles (fractions of the image).
  List<(double, double)>? _trail(Features features, PoseFrame frame) {
    final path = _lastPath;
    final ax = features.measures['ankle_x'], ay = features.measures['ankle_y'];
    final torso = _extractor.torsoLength;
    if (path == null || ax == null || ay == null || torso <= 0) return null;
    return [
      for (final (x, y) in path.points)
        ((ax + x) * torso / frame.width, (ay + y) * torso / frame.height),
    ];
  }

  SetStatus _status(int t) => SetStatus(
    index: _set,
    count: _setCount,
    completed: List.unmodifiable(_setCounts),
    restRemainingS: _restUntil == null ? null : (_restUntil! - t) / 1e6,
    done: _done,
  );

  /// Active rest screen: the user skips the rest, the next set starts at the next image.
  void skipRest(int t) {
    if (_restUntil != null) _restUntil = t;
  }

  /// Active rest screen: a few more seconds of rest (no effect outside a rest).
  void extendRest(int seconds) {
    if (_restUntil != null) _restUntil = _restUntil! + seconds * 1000000;
  }

  /// F4: closes the current set at [t] (target reached, or the user moved on).
  void endSet(int t) {
    if (_done || _restUntil != null) return;
    final target = plan.targetReps;
    _setCounts.add(_setCount);
    if (target != null && _setCount >= target) {
      _streak++;
      if (_streak > _bestStreak) _bestStreak = _streak;
    } else {
      _streak = 0;
    }
    if (_set >= plan.sets) {
      _done = true;
    } else {
      _restUntil = t + plan.restS * 1000000;
    }
  }

  final FeatureExtractor _extractor;

  /// D1: swaps undone and aberrant points hidden, before the filter (`lab/posecoach/clean.py`).
  final SkeletonGuard _guard;

  /// A1: `stabilizer.method` (One Euro) before the features; the view, the review clips and the
  /// fall surveillance keep the raw skeleton.
  final Stabilizer _stabilizer;
  final RepCounter _counter;
  final FormChecker _form;
  final FatigueMonitor _fatigue;
  final ViewDetector _viewer;
  final RepQualityMonitor _quality;
  final AnomalyDetector _anomaly;
  final PerformanceMonitor _performance;

  /// Normalized images of the last [_bufferUs] microseconds, and the best clean repetition.
  static const _bufferUs = 8000000;
  static const _ghostJoint = {'squat': 'knee', 'dips': 'elbow'};
  final _buffer = <(int, GhostSample)>[];
  List<GhostSample>? _ghostRef;
  double _ghostBottom = double.infinity;
  final _reps = <SessionRep>[];

  /// F6: raw images of the last [_bufferUs] microseconds, and those of each attempt (memory only).
  final _raw = <PoseFrame>[];
  final _clips = <List<PoseFrame>>[];
  int? _firstT, _lastT;

  List<SessionRep> get reps => List.unmodifiable(_reps);

  /// B3: counting angle of every analysed image (microseconds, degrees), for the bilan curve.
  List<(int, double)> get trace => List.unmodifiable(_trace);
  final _trace = <(int, double)>[];

  /// One image; [frame] is null when no usable skeleton was found at time [t] (microseconds).
  SessionUpdate process(PoseFrame? frame, int t) {
    _firstT ??= t;
    _lastT = t;
    final speed = _performance.update(t);
    final rest = _restUntil;
    if (rest != null && t >= rest) {
      // Next set: counting and velocity loss start again (VL is measured within a set).
      _restUntil = null;
      _set++;
      _setCount = 0;
      _counter.reset();
      _fatigue.reset();
    }
    if (_done || _restUntil != null || frame == null) {
      return SessionUpdate(
        _total,
        null,
        _counter.state,
        frame != null,
        set: _status(t),
        performance: speed,
        fps: _performance.fps,
      );
    }
    _raw.add(frame);
    while (_raw.first.t < t - _bufferUs) {
      _raw.removeAt(0);
    }
    final detected = _viewer.update(frame);
    final (guarded, _) = _guard.update(frame);
    final smooth = _stabilizer.appliesTo(exercise)
        ? _stabilizer.update(guarded)
        : guarded;
    final features = _extractor.process(smooth);
    final normalized = normalize(smooth, thresholds.visibilityMin);
    final joint = _ghostJoint[exercise];
    final angle = joint == null ? null : countingAngle(features, joint);
    if (normalized != null && angle != null) {
      _buffer.add((t, GhostSample(angle, normalized.points)));
      while (_buffer.first.$1 < t - _bufferUs) {
        _buffer.removeAt(0);
      }
    }
    if (countingAngle(features, exercise == 'dips' ? 'elbow' : 'knee')
        case final a?) {
      _trace.add((t, a));
    }
    final event = _counter.update(features, exercise);
    SessionRep? rep;
    if (event != null) {
      final checked = speed == Performance.normal;
      final errors = <String>{
        ...event.errors,
        if (checked) ..._form.check(event.features, exercise),
      }.toList();
      final quality = _quality.update(event, exercise);
      final tempo = repTempo(event, exercise, thresholds);
      final diffs = [for (final f in event.features) ?kneeDifference(f)];
      rep = SessionRep(
        event.index,
        event.counted,
        errors,
        event.startT,
        event.endT,
        _fatigue.update(event, exercise),
        exercise == 'jump_squat' ? jumpHeight(event, thresholds) : null,
        quality,
        tempo,
        repPaths(event),
        checked,
        repScore(
          thresholds,
          exercise: exercise,
          minAngle: tempo?.minAngle,
          errors: checked ? errors.length : null,
          descentS: tempo?.descentS,
          regularity: quality?.score,
          kneeDiff: diffs.isEmpty
              ? null
              : diffs.reduce((a, b) => a + b) / diffs.length,
          view: view,
        ),
        tempo == null
            ? null
            : _anomaly.update(
                tempo.rangeDeg,
                tempo.descentS,
                tempo.ascentS,
                learn: event.counted && errors.isEmpty,
              ),
      );
      if (rep.paths?.shoulder case final shoulder?) _lastPath = shoulder;
      _reps.add(rep);
      _clips.add([
        for (final f in _raw)
          if (f.t >= event.startT && f.t <= event.endT) f,
      ]);
      // Strict needs the posture rules: without them (slow phone) it is suspended.
      if (plan.strict && checked ? rep.clean : rep.counted) {
        _setCount++;
        _total++;
        final target = plan.targetReps;
        if (target != null && _setCount >= target) endSet(t);
      }
      if (event.counted && errors.isEmpty && joint != null) {
        final samples = [
          for (final (ts, g) in _buffer)
            if (ts >= event.startT && ts <= event.endT) g,
        ];
        final bottom = samples.isEmpty
            ? double.infinity
            : samples.map((g) => g.angle).reduce((a, b) => a < b ? a : b);
        if (samples.length >= 3 && bottom < _ghostBottom) {
          _ghostRef = samples;
          _ghostBottom = bottom;
        }
      }
    }
    List<Pt?>? ghost;
    final reference = _ghostRef;
    if (reference != null && normalized != null && angle != null) {
      final points = pick(reference, angle, _counter.state);
      if (points != null) {
        ghost = [
          for (final p in place(points, normalized.origin, normalized.scale))
            if (p == null) null else (p.$1 / frame.width, p.$2 / frame.height),
        ];
      }
    }
    return SessionUpdate(
      _total,
      rep,
      _counter.state,
      true,
      detectedView: detected,
      obliqueView: detected == null && _viewer.settled,
      ghost: ghost,
      set: _status(t),
      trail: _trail(features, frame),
      performance: speed,
      fps: _performance.fps,
      features: features,
      smoothFrame: smooth,
    );
  }

  /// F6: the best and the worst repetition, to replay on the bilan.
  SessionReview review() => SessionReview.choose(_reps, _clips);

  SessionSummary summary() {
    final counts = <String, int>{};
    for (final rep in _reps) {
      for (final code in rep.errors) {
        counts[code] = (counts[code] ?? 0) + 1;
      }
    }
    final first = _firstT, last = _lastT;
    var maxLoss = 0.0, alerts = 0;
    double? bestJump;
    var scoreSum = 0.0, scored = 0;
    final tempos = [
      for (final rep in _reps)
        if (rep.counted && rep.tempo != null) rep.tempo!,
    ];
    final ratios = [
      for (final rep in _reps)
        if (rep.counted && rep.paths?.shoulder?.ratio != null)
          rep.paths!.shoulder!.ratio!,
    ];
    double mean(double Function(RepTempo) of) =>
        tempos.map(of).reduce((a, b) => a + b) / tempos.length;
    for (final rep in _reps) {
      final j = rep.jump;
      if (j != null && (bestJump == null || j.heightM > bestJump)) {
        bestJump = j.heightM;
      }
      final q = rep.quality;
      if (q != null) {
        scoreSum += q.score;
        scored++;
      }
      final f = rep.fatigue;
      if (f == null) continue;
      if (f.lossPct > maxLoss) maxLoss = f.lossPct;
      if (f.alert) alerts++;
    }
    return SessionSummary(
      view: view,
      maxLossPct: maxLoss,
      bestJumpM: bestJump,
      meanRegularity: scored == 0 ? null : scoreSum / scored,
      meanTempo: tempos.isEmpty
          ? null
          : RepTempo(
              mean((t) => t.descentS),
              mean((t) => t.bottomS),
              mean((t) => t.ascentS),
              mean((t) => t.minAngle),
              mean((t) => t.rangeDeg),
            ),
      fatigueAlerts: alerts,
      exercise: exercise,
      counted: _total,
      strict: plan.strict,
      targetReps: plan.targetReps,
      setCounts: [..._setCounts, if (!_done && _setCount > 0) _setCount],
      bestStreak: _bestStreak,
      uncheckedReps: _reps.where((r) => !r.formChecked).length,
      atypicalReps: _reps
          .where((r) => r.anomaly != null && r.anomaly!.atypical)
          .length,
      meanScore: meanRepScore([
        for (final r in _reps)
          if (r.counted && r.score != null) r.score!,
      ]),
      meanShoulderRatio: ratios.isEmpty
          ? null
          : ratios.reduce((a, b) => a + b) / ratios.length,
      attempts: _reps.length,
      errorCounts: counts,
      seconds: first == null || last == null ? 0 : (last - first) / 1e6,
    );
  }
}
