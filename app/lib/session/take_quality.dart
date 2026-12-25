/// Lab: a quality diagnostic right after each take, so a bad take is redone on the spot.
/// Limits from thresholds.json: `import.min_fps` (rate) and `form.max_invisible_ratio`
/// (share of images allowed without a complete skeleton). Repetitions are counted with the
/// app's own pipeline (SessionController), as they would be live.
library;

import 'dart:io';

import '../core/image_quality.dart' show framingLandmarks;
import '../core/model.dart';
import '../core/recording.dart' show recordableExercises;
import '../core/thresholds.dart';

import 'package:flutter/widgets.dart' show AppLifecycleState;

import 'session_controller.dart';

/// Exercises with repetitions, counted by the coach.
const coachedExercises = {'squat', 'dips', 'jump_squat'};

class TakeDiagnostic {
  const TakeDiagnostic({
    required this.seconds,
    required this.fps,
    required this.completeShare,
    required this.counted,
    required this.problems,
    this.expectedReps,
  });

  final double seconds;
  final double? fps;

  /// Images with every framing landmark visible, over all analysed images.
  final double completeShare;

  /// Repetitions counted live; null for a take without repetitions (fall, rest, sit…).
  final int? counted;
  final int? expectedReps;
  final List<String> problems;

  bool get valid => problems.isEmpty;
}

/// [frames]: the recorded images with a pose; [missed]: analysed images without a person.
TakeDiagnostic diagnoseTake(
  List<PoseFrame> frames,
  Thresholds t, {
  required String exercise,
  required String view,
  int missed = 0,
  int? expectedReps,
}) {
  final problems = <String>[];
  if (frames.length < 2) {
    return TakeDiagnostic(
      seconds: 0,
      fps: null,
      completeShare: 0,
      counted: 0,
      expectedReps: expectedReps,
      problems: const ['Prise vide : personne détectée trop peu de temps'],
    );
  }
  final seconds = (frames.last.t - frames.first.t) / 1e6;
  final fps = seconds > 0 ? (frames.length - 1) / seconds : null;
  final vmin = t.visibilityMin;
  final complete = frames
      .where((f) => framingLandmarks.every((i) => f.landmarks[i].v >= vmin))
      .length;
  final share = complete / (frames.length + missed);
  int? counted;
  if (coachedExercises.contains(exercise)) {
    final controller = SessionController(t, exercise: exercise, view: view);
    for (final f in frames) {
      controller.process(f, f.t);
    }
    counted = controller.summary().counted;
  }
  final minFps = t.value('import', 'min_fps');
  if (fps == null || fps < minFps) {
    problems.add(
      'Cadence ${fps?.toStringAsFixed(1) ?? '?'} img/s < ${minFps.round()} : '
      'fermer les autres apps, plus de lumière',
    );
  }
  final maxInvisible = t.value('form', 'max_invisible_ratio');
  if (share < 1 - maxInvisible) {
    problems.add(
      'Squelette complet sur ${(100 * share).round()} % des images '
      '(< ${(100 * (1 - maxInvisible)).round()} %) : reculer, tout le corps dans l’image',
    );
  }
  if (expectedReps != null && counted != null && counted != expectedReps) {
    problems.add(
      '$counted répétitions comptées pour $expectedReps annoncées : '
      'vérifier la vue et l’amplitude',
    );
  }
  return TakeDiagnostic(
    seconds: seconds,
    fps: fps,
    completeShare: share,
    counted: counted,
    expectedReps: expectedReps,
    problems: problems,
  );
}

/// Consent is given for one pseudonym: changing the pseudonym withdraws it.
bool consentAfterEdit({
  required bool consent,
  required String consentedFor,
  required String pseudonym,
}) => consent && pseudonym == consentedFor;

/// Written beside, flushed, then renamed: a take is never left half-written.
Future<void> writeAtomically(File file, String content) async {
  final tmp = File('${file.path}.tmp');
  await tmp.writeAsString(content, flush: true);
  await tmp.rename(file.path);
}

/// Live, during a take: share of images with the whole framing skeleton over the last
/// `lab.live_window_s` seconds, so a volunteer leaving the frame is seen at once.
class LiveCompleteness {
  LiveCompleteness(Thresholds t)
    : _window = (t.value('lab', 'live_window_s') * 1e6).round(),
      _vmin = t.visibilityMin;

  final int _window;
  final double _vmin;
  final _samples = <(int, bool)>[];

  /// [frame] null: analysed image without a person (counts as incomplete).
  /// Returns the share in [0, 1].
  double add(int t, PoseFrame? frame) {
    final complete =
        frame != null &&
        framingLandmarks.every((i) => frame.landmarks[i].v >= _vmin);
    _samples.add((t, complete));
    while (_samples.isNotEmpty && _samples.first.$1 <= t - _window) {
      _samples.removeAt(0);
    }
    return _samples.where((s) => s.$2).length / _samples.length;
  }

  void reset() => _samples.clear();
}

/// True when the app really leaves the screen (background), not for a passing
/// `inactive` (Control Center, notification, permission dialog).
bool leavesForeground(AppLifecycleState state) =>
    state == AppLifecycleState.hidden || state == AppLifecycleState.paused;

/// Takes recorded on [day], per exercise, from the CSV file names
/// (`rec_<YYYYMMDD>_<subject>_<exercise>_<view>_<source>[_n].csv`). Exercises may contain
/// '_' (jump_squat, lie_down): the longest known name wins. Unknown names are ignored.
Map<String, int> takesOn(Iterable<String> fileNames, DateTime day) {
  String two(int v) => v.toString().padLeft(2, '0');
  final prefix = 'rec_${day.year}${two(day.month)}${two(day.day)}_';
  final known = [...recordableExercises]
    ..sort((a, b) => b.length.compareTo(a.length));
  final counts = <String, int>{};
  for (final name in fileNames) {
    if (!name.startsWith(prefix) || !name.endsWith('.csv')) continue;
    final rest = name.substring(prefix.length);
    final cut = rest.indexOf('_');
    if (cut < 0) continue;
    final afterSubject = rest.substring(cut + 1);
    for (final e in known) {
      if (afterSubject.startsWith('${e}_')) {
        counts[e] = (counts[e] ?? 0) + 1;
        break;
      }
    }
  }
  return counts;
}
