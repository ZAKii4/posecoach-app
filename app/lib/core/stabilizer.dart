/// M3 / A1: smoothing of every coordinate of a [PoseFrame] with the filter named by
/// `stabilizer.method` (mirror of `lab/posecoach/stabilizer.py`; parity checked by
/// `test/core/parity_test.dart` for every method). Concept: docs/concepts/10-one-euro-filter.md.
library;

import 'dart:math' as math;

import 'model.dart';
import 'thresholds.dart';

/// Constant-velocity Kalman filter for one coordinate. State: [position, velocity].
class Kalman1D {
  Kalman1D(this.q, this.r);

  /// Intensity of the random acceleration, and default variance of a measurement.
  final double q, r;

  bool _started = false;
  double _p = 0, _v = 0, _t = 0;
  // Covariance [[c00, c01], [c10, c11]].
  double _c00 = 1, _c01 = 0, _c10 = 0, _c11 = 1;

  /// Predict to time [t] (seconds), then correct with [measurement]. [variance] replaces R
  /// for this measurement. Returns null when the time does not increase.
  double? update(double measurement, double t, [double? variance]) {
    if (!t.isFinite) return null;
    if (!_started) {
      _started = true;
      _p = measurement;
      _v = 0;
      _t = t;
      return measurement;
    }
    final dt = t - _t;
    if (!(dt > 0)) return null;
    _t = t;
    // x = F x, with F = [[1, dt], [0, 1]].
    _p += dt * _v;
    // P = F P F^T + Q.
    final f00 = _c00 + dt * _c10, f01 = _c01 + dt * _c11;
    final n00 = f00 + dt * f01, n01 = f01;
    final n10 = _c10 + dt * _c11, n11 = _c11;
    _c00 = n00 + q * dt * dt * dt / 3;
    _c01 = n01 + q * dt * dt / 2;
    _c10 = n10 + q * dt * dt / 2;
    _c11 = n11 + q * dt;

    final s = _c00 + (variance ?? r);
    final k0 = _c00 / s, k1 = _c10 / s;
    final innovation = measurement - _p;
    _p += k0 * innovation;
    _v += k1 * innovation;
    final r00 = _c00, r01 = _c01;
    _c00 -= k0 * r00;
    _c01 -= k0 * r01;
    _c10 -= k1 * r00;
    _c11 -= k1 * r01;
    return _p;
  }
}

/// Smoothing factor of a first-order low-pass filter of cutoff [cutoff] Hz.
double _alpha(double cutoff, double dt) =>
    1 / (1 + 1 / (2 * math.pi * cutoff * dt));

/// One Euro filter (Casiez et al., CHI 2012): a low-pass filter whose cutoff rises with speed.
class OneEuroFilter {
  OneEuroFilter(this.minCutoff, this.beta, this.dCutoff);

  final double minCutoff, beta, dCutoff;
  double? _value;
  double _speed = 0, _t = 0;

  /// Filter one sample taken at [t] seconds. [weight] (0 < weight <= 1) multiplies the cutoff:
  /// a doubtful measurement moves the output less. Null when the time does not increase.
  double? update(double measurement, double t, [double weight = 1]) {
    if (!measurement.isFinite || !t.isFinite) return null;
    final value = _value;
    if (value == null) {
      _value = measurement;
      _t = t;
      return measurement;
    }
    final dt = t - _t;
    if (!(dt > 0)) return null;
    _t = t;
    final rawSpeed = (measurement - value) / dt;
    _speed += _alpha(dCutoff, dt) * (rawSpeed - _speed);
    final a = _alpha(weight * (minCutoff + beta * _speed.abs()), dt);
    return _value = value + a * (measurement - value);
  }
}

/// Mean of the last [window] samples (the unweighted baseline).
class MovingAverage {
  MovingAverage(this.window);

  final int window;
  final _values = <double>[];

  double? update(double value) {
    if (!value.isFinite) return null;
    _values.add(value);
    if (_values.length > window) _values.removeAt(0);
    var sum = 0.0;
    for (final v in _values) {
      sum += v;
    }
    return sum / _values.length;
  }
}

const stabilizerMethods = ['none', 'moving_average', 'kalman', 'one_euro'];

/// With w = max(v, floor)^2, a point the model is unsure about moves the estimate less: Kalman
/// uses the variance `kalman.measurement_noise / w`, One Euro the cutoff
/// `w * (min_cutoff + beta * |speed|)`; the moving average is unweighted. For every method, a
/// point below `visibility_min` or with a non-finite coordinate is not filtered and its filter
/// is dropped; a non-finite point leaves as invisible (v = 0). A gap longer than
/// `stabilizer.reset_gap_s` restarts every filter.
class Stabilizer {
  Stabilizer(Thresholds thresholds)
    : method = thresholds.text('stabilizer', 'method'),
      _q = thresholds.value('kalman', 'process_noise'),
      _r = thresholds.value('kalman', 'measurement_noise'),
      _minCutoff = thresholds.value('one_euro', 'min_cutoff'),
      _beta = thresholds.value('one_euro', 'beta'),
      _dCutoff = thresholds.value('one_euro', 'd_cutoff'),
      _window = thresholds.value('moving_average', 'window').round(),
      _floor = thresholds.value('stabilizer', 'visibility_floor'),
      _resetGapS = thresholds.value('stabilizer', 'reset_gap_s'),
      _visibilityMin = thresholds.visibilityMin,
      exercises = List<String>.unmodifiable(
        (thresholds.data['stabilizer'] as Map<String, dynamic>)['exercises']
            as List,
      ) {
    if (!stabilizerMethods.contains(method)) {
      throw ArgumentError(
        'stabilizer.method must be one of $stabilizerMethods, got $method',
      );
    }
  }

  final String method;

  /// Smoothing is for these exercises only: a jump height is a flight time, and a causal
  /// filter moves the take-off and landing instants (A1).
  final List<String> exercises;

  bool appliesTo(String exercise) => exercises.contains(exercise);
  final double _q,
      _r,
      _minCutoff,
      _beta,
      _dCutoff,
      _floor,
      _resetGapS,
      _visibilityMin;
  final int _window;
  final _filters = <int, Object>{};
  double? _lastT;

  double? _filter(int key, double value, double t, double w) {
    final f = _filters.putIfAbsent(
      key,
      () => switch (method) {
        'kalman' => Kalman1D(_q, _r),
        'one_euro' => OneEuroFilter(_minCutoff, _beta, _dCutoff),
        _ => MovingAverage(_window),
      },
    );
    return switch (f) {
      Kalman1D k => k.update(value, t, _r / w),
      OneEuroFilter o => o.update(value, t, w),
      MovingAverage m => m.update(value),
      _ => null,
    };
  }

  void reset() {
    _filters.clear();
    _lastT = null;
  }

  PoseFrame update(PoseFrame frame) {
    if (method == 'none') return frame;
    final t = frame.t / 1000000;
    final last = _lastT;
    if (last != null && !(t - last > 0 && t - last <= _resetGapS)) {
      _filters.clear();
    }
    _lastT = t;
    final smoothed = <Landmark>[];
    for (var index = 0; index < frame.landmarks.length; index++) {
      final p = frame.landmarks[index];
      final finite =
          p.x.isFinite && p.y.isFinite && p.z.isFinite && p.v.isFinite;
      if (!finite) {
        _drop(index);
        smoothed.add(const Landmark(0, 0, 0, 0));
      } else if (!(p.v >= _visibilityMin)) {
        _drop(index);
        smoothed.add(p);
      } else {
        final v = p.v > _floor ? p.v : _floor;
        final w = v * v;
        double filter(int axis, double value) =>
            _filter(index * 3 + axis, value, t, w) ?? value;

        smoothed.add(
          Landmark(filter(0, p.x), filter(1, p.y), filter(2, p.z), p.v),
        );
      }
    }
    return PoseFrame(
      frame.t,
      smoothed,
      frame.width,
      frame.height,
      frame.quality,
    );
  }

  void _drop(int index) {
    for (var axis = 0; axis < 3; axis++) {
      _filters.remove(index * 3 + axis);
    }
  }
}
