import 'dart:collection';

/// Frames per second over a sliding window of timestamps in microseconds.
class FpsMeter {
  FpsMeter({this.window = 30});

  final int window;
  final Queue<int> _times = Queue<int>();

  double? tick(int t) {
    _times.add(t);
    if (_times.length > window + 1) _times.removeFirst();
    final span = _times.last - _times.first;
    return _times.length < 2 || span <= 0
        ? null
        : (_times.length - 1) * 1e6 / span;
  }

  void reset() => _times.clear();
}
