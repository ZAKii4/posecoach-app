/// M5: repetition counting. Python mirror (and full description): `lab/posecoach/reps.py`.
library;

import 'dart:math' as math;

import '../core/features.dart';
import '../core/median.dart';
import '../core/thresholds.dart';

enum RepState { up, descending, bottom, ascending, airborne }

class RepEvent {
  const RepEvent(
    this.index,
    this.startT,
    this.endT,
    this.counted,
    this.errors,
    this.features,
  );

  final int index, startT, endT;
  final bool counted;
  final List<String> errors;
  final List<Features> features;
}

const _countingJoint = {'squat': 'knee', 'dips': 'elbow', 'jump_squat': 'knee'};
const _shallowError = {'squat': 'depth', 'dips': 'rom_bottom'};

/// Mean of the visible sides, null if neither is visible.
double? countingAngle(Features features, String joint) {
  final visible = [
    for (final side in const ['l', 'r'])
      if (features.angles['${joint}_$side'] case final a? when a.isFinite) a,
  ];
  if (visible.isEmpty) return null;
  return visible.reduce((a, b) => a + b) / visible.length;
}

/// Height of the ankles in pixels (y down). `ankle_y` is divided by the longest torso seen so
/// far, which grows: two images can only be compared once brought to the same scale.
double? anklePx(Features features) {
  final ankle = features.measures['ankle_y'];
  return ankle == null ? null : ankle * torsoPx(features);
}

double torsoPx(Features features) => features.measures['torso_px'] ?? 1;

class RepCounter {
  RepCounter(this.thresholds) {
    reset();
  }

  final Thresholds thresholds;
  int count = 0;
  RepState state = RepState.up;
  String? _exercise;
  bool _armed = false, _flew = false;
  List<Features> _frames = [];
  double _peak = 0, _lowest = 0;
  int? _nearTopSince, _lastSeen, _offGroundSince;
  int _landedT = 0;
  final List<double> _recent = [], _ground = [];

  double _rule(String key) => thresholds.value('reps', key);

  void reset() {
    count = 0;
    _exercise = null;
    _dropAttempt();
  }

  /// The torso length changed (see `SessionController.rescale`): the ground height
  /// is measured again. The count and the current attempt stay.
  void rescale() => _ground.clear();

  void _dropAttempt() {
    state = RepState.up;
    _armed = false;
    _flew = false;
    _frames = [];
    _peak = 0;
    _lowest = 0;
    _nearTopSince = null;
    _lastSeen = null;
    _recent.clear();
    _ground.clear();
    _offGroundSince = null;
  }

  void _push(List<double> window, double value) {
    window.add(value);
    if (window.length > _rule('median_window')) window.removeAt(0);
  }

  RepEvent? update(Features features, String exercise) {
    final joint = _countingJoint[exercise];
    if (joint == null) throw UnsupportedError('cannot count $exercise');
    if (exercise != _exercise) {
      _dropAttempt();
      _exercise = exercise;
    }
    final up = thresholds.value(exercise, 'angle_up');
    final down = thresholds.value(exercise, 'angle_down');
    final margin = _rule('hysteresis_margin');
    final raw = countingAngle(features, joint);

    final lastSeen = _lastSeen;
    if (lastSeen != null && features.t - lastSeen > _rule('max_gap_s') * 1e6) {
      _dropAttempt();
    }
    if (state != RepState.up) _frames.add(features);
    if (raw == null) return null;
    _lastSeen = features.t;
    _push(_recent, raw);
    if (_recent.length < _rule('median_window')) return null;
    final angle = median(_recent);
    if (exercise == 'jump_squat') {
      return _updateJump(features, angle, up, down, margin);
    }

    if (state == RepState.up) {
      if (angle >= up - margin) {
        _armed = true;
        return null;
      }
      if (!_armed) return null;
      state = RepState.descending;
      _frames = [features];
      _lowest = angle;
      _nearTopSince = null;
    }

    _lowest = math.min(_lowest, angle);
    final partial = down + _rule('partial_extension_ratio') * (up - down);
    final topError = [if (exercise == 'dips') 'rom_top'];

    if (state == RepState.descending && angle <= down) {
      state = RepState.bottom;
    } else if (state == RepState.bottom && angle > down + margin) {
      state = RepState.ascending;
      _peak = angle;
    } else if (state == RepState.ascending) {
      _peak = math.max(_peak, angle);
      if (angle <= down && _peak >= partial) {
        final event = _close(features.t, true, topError);
        state = RepState.bottom;
        _frames = [features];
        _nearTopSince = null;
        return event;
      }
    }

    if (angle < up - margin) {
      _nearTopSince = null;
    } else {
      _nearTopSince ??= features.t;
    }

    final locked = angle >= up;
    final since = _nearTopSince;
    final held =
        since != null && features.t - since >= _rule('top_hold_s') * 1e6;
    if (!locked && !held) return null;
    final counted = state != RepState.descending;
    state = RepState.up;
    if (!counted && !locked && _lowest >= partial) {
      return null; // a wobble near the top, not an attempt
    }
    if (!counted) {
      return _close(features.t, false, [_shallowError[exercise]!]);
    }
    return _close(features.t, true, locked ? const [] : topError);
  }

  /// A jump is preparation, flight, landing: only flight makes it count.
  RepEvent? _updateJump(
    Features features,
    double angle,
    double up,
    double down,
    double margin,
  ) {
    final ankle = anklePx(features);
    final flight = thresholds.value('jump_squat', 'flight_rise');
    final rise = ankle != null && _ground.isNotEmpty
        ? (median(_ground) - ankle) /
              torsoPx(features) // y grows downwards
        : null;

    // Nobody flies that long: the person or the phone has moved, the ground is elsewhere.
    if (rise != null &&
        rise >= flight * thresholds.value('jump_squat', 'ground_ratio')) {
      final since = _offGroundSince ??= features.t;
      if (features.t - since >
          thresholds.value('jump_squat', 'max_flight_s') * 1e6) {
        _dropAttempt();
        return null;
      }
    } else if (rise != null) {
      _offGroundSince = null;
    }

    if (rise != null && rise > flight) {
      if (state != RepState.up) {
        state = RepState.airborne;
        _flew = true;
        _nearTopSince = null;
      }
      return null;
    }
    if (ankle != null &&
        (rise == null ||
            rise < flight * thresholds.value('jump_squat', 'ground_ratio'))) {
      _push(_ground, ankle);
    } else if (state == RepState.airborne) {
      return null; // not clearly landed yet
    }

    if (state == RepState.up) {
      if (angle >= up - margin) {
        _armed = true;
      } else if (_armed) {
        state = RepState.descending;
        _frames = [features];
        _lowest = angle;
        _flew = false;
        _nearTopSince = null;
      }
      return null;
    }
    if (state == RepState.airborne) {
      state = RepState.ascending; // landed
      _landedT = features.t;
    } else if (!_flew) {
      _lowest = math.min(_lowest, angle); // depth of the preparation only
    }

    if (angle < up - margin) {
      _nearTopSince = null;
      return null;
    }
    _nearTopSince ??= features.t;
    final held = features.t - _nearTopSince! >= _rule('top_hold_s') * 1e6;
    // Without flight, wait: the knees are straight again just before take-off.
    // After a flight, give the knees time to bend and absorb the landing.
    final absorbed = features.t - _landedT >= _rule('landing_s') * 1e6;
    if (!held && !(_flew && absorbed && angle >= up)) return null;
    state = RepState.up;
    if (!_flew) return null;
    return _close(features.t, true, [if (_lowest > down) 'depth']);
  }

  RepEvent? _close(int endT, bool counted, List<String> errors) {
    final startT = _frames.first.t;
    if (endT - startT < _rule('min_rep_s') * 1e6) return null;
    if (counted) count++;
    return RepEvent(count, startT, endT, counted, errors, List.of(_frames));
  }
}
