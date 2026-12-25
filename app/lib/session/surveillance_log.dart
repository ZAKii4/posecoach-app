/// B3 "Sérénité": what the surveillance screen tells the person watching, kept on the phone.
/// - a status (watching, person not seen, possible fall, alert) and a confidence: the mean
///   visibility of the 33 points over `surveillance.confidence_window_s`;
/// - a log of the changes of status, at most `surveillance.log_max_events` lines, in memory.
library;

import 'dart:collection';

import '../core/model.dart';
import '../core/thresholds.dart';
import '../fall/fall_detector.dart';
import 'surveillance_controller.dart';

enum WatchStatus { watching, unseen, possibleFall, alert, test, interrupted }

const watchLabels = {
  WatchStatus.watching: 'Surveillance active',
  WatchStatus.unseen: 'Personne non visible',
  WatchStatus.possibleFall: 'Chute possible',
  WatchStatus.alert: 'Alerte chute',
  WatchStatus.test: 'Test de l’alerte',
  WatchStatus.interrupted: 'Surveillance interrompue',
};

class WatchEvent {
  const WatchEvent(this.t, this.status, [this.note]);
  final int t;
  final WatchStatus status;
  final String? note;
}

/// "45 s", "3 min", "2 h 05": how long nobody was watching.
String gapText(Duration gap) {
  if (gap.inSeconds < 60) return '${gap.inSeconds} s';
  if (gap.inMinutes < 60) return '${gap.inMinutes} min';
  return '${gap.inHours} h ${(gap.inMinutes % 60).toString().padLeft(2, '0')}';
}

class SurveillanceLog {
  SurveillanceLog(Thresholds t)
    : maxEvents = t.value('surveillance', 'log_max_events').round(),
      windowUs = (t.value('surveillance', 'confidence_window_s') * 1e6).round();

  final int maxEvents, windowUs;
  final events = <WatchEvent>[];
  final _visibility = Queue<(int, double)>();
  WatchStatus? status;

  /// Mean visibility over the last second, 0..1; null before the first image with a pose.
  double? confidence;

  static WatchStatus statusOf(SurveillanceUpdate update, bool posed) {
    if (update.alerting) return WatchStatus.alert;
    if (update.state == FallState.impact ||
        update.state == FallState.confirming) {
      return WatchStatus.possibleFall;
    }
    return posed ? WatchStatus.watching : WatchStatus.unseen;
  }

  void update(PoseFrame? frame, int t, SurveillanceUpdate update) {
    if (frame != null) {
      final mean =
          frame.landmarks.fold(0.0, (s, p) => s + p.v) / frame.landmarks.length;
      _visibility.add((t, mean));
    }
    while (_visibility.isNotEmpty && t - _visibility.first.$1 > windowUs) {
      _visibility.removeFirst();
    }
    confidence = _visibility.isEmpty
        ? null
        : _visibility.fold(0.0, (s, e) => s + e.$2) / _visibility.length;
    final now = statusOf(update, frame != null);
    if (now != status) add(WatchEvent(t, now));
    status = now;
  }

  void add(WatchEvent event) {
    events.add(event);
    if (events.length > maxEvents) events.removeAt(0);
  }
}
