/// Lot 2, F8: is the phone fast enough for the posture advice, and for counting?
///
/// Images analyzed per second over the last `performance.window_s` seconds (no decision before
/// a full window). Below `min_form_fps` the posture rules are switched off (the shortest repetition,
/// `reps.min_rep_s`, would have too few images); below `min_count_fps` the counter is flagged as
/// unreliable. Leaving a degraded level needs `recover_ratio` times its threshold (no flicker).
/// A gap longer than the window (camera paused) starts a new window.
library;

import 'dart:collection';

import 'thresholds.dart';

enum Performance { normal, noForm, tooSlow }

class PerformanceMonitor {
  PerformanceMonitor(Thresholds t)
    : _formFps = t.value('performance', 'min_form_fps'),
      _countFps = t.value('performance', 'min_count_fps'),
      _windowUs = (t.value('performance', 'window_s') * 1e6).round(),
      _recover = t.value('performance', 'recover_ratio');

  final double _formFps, _countFps, _recover;
  final int _windowUs;
  final _times = Queue<int>();
  int? _start;
  Performance _level = Performance.normal;
  double? _fps;

  /// Images per second over the last full window; null before one.
  double? get fps => _fps;
  Performance get level => _level;

  Performance update(int t) {
    if (_times.isNotEmpty && t - _times.last > _windowUs) {
      _times.clear();
      _start = null;
      _fps = null;
    }
    _start ??= t;
    _times.add(t);
    while (_times.first < t - _windowUs) {
      _times.removeFirst();
    }
    final span = _times.last - _times.first;
    if (t - _start! < _windowUs || span <= 0) return _level;
    final fps = (_times.length - 1) * 1e6 / span;
    _fps = fps;
    var level = fps < _countFps
        ? Performance.tooSlow
        : fps < _formFps
        ? Performance.noForm
        : Performance.normal;
    if (level == Performance.normal &&
        _level != Performance.normal &&
        fps < _formFps * _recover) {
      level = Performance.noForm;
    }
    if (level == Performance.noForm &&
        _level == Performance.tooSlow &&
        fps < _countFps * _recover) {
      level = Performance.tooSlow;
    }
    return _level = level;
  }
}
