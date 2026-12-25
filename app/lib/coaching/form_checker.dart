/// M6: posture rules on one repetition. Python mirror: `lab/posecoach/form.py`.
library;

import 'dart:math' as math;

import '../core/features.dart';
import '../core/median.dart';
import '../core/thresholds.dart';
import 'rep_counter.dart';

class FormChecker {
  FormChecker(this.thresholds, this.view);

  final Thresholds thresholds;

  /// "profil" (the trunk is judged) or "face" (the knees are judged).
  final String view;

  List<String> check(List<Features> rep, String exercise) {
    double limit(String key) => thresholds.value(exercise, key);
    final errors = <String>[];
    final joint = exercise == 'dips' ? 'elbow' : 'knee';
    final angle = _series([for (final f in rep) countingAngle(f, joint)]);
    final trunk = _series([for (final f in rep) f.angles['trunk']]);

    if (angle.isNotEmpty) {
      final lowest = angle.reduce(math.min);
      if (exercise == 'dips') {
        if (lowest > limit('angle_down')) {
          errors.add('rom_bottom');
        } else if (angle.sublist(angle.indexOf(lowest)).reduce(math.max) <
            limit('angle_up')) {
          errors.add('rom_top');
        }
      } else if (lowest > limit('angle_down')) {
        errors.add('depth');
      }
    }

    final hasTrunkLimit = (thresholds.data[exercise] as Map).containsKey(
      'trunk_max',
    );
    if (view == 'profil' && trunk.isNotEmpty && hasTrunkLimit) {
      if (trunk.reduce(math.max) > limit('trunk_max')) errors.add('trunk');
    }

    if (view == 'face' && exercise != 'dips') {
      final ratio = _series([
        for (final f in rep) f.measures['knee_ankle_ratio'],
      ]);
      if (ratio.isNotEmpty &&
          ratio.reduce(math.min) <
              thresholds.value('form', 'knee_ankle_ratio_min')) {
        errors.add('knees_in');
      }
    }

    if (exercise == 'jump_squat' && _stiffLanding(rep)) {
      errors.add('landing_stiff');
    }
    return errors;
  }

  /// Visible values, median filtered; empty if too many are missing.
  List<double> _series(List<double?> values) {
    final visible = values.nonNulls.toList();
    final hidden = values.length - visible.length;
    if (visible.isEmpty ||
        hidden >
            thresholds.value('form', 'max_invisible_ratio') * values.length) {
      return [];
    }
    final half = thresholds.value('reps', 'median_window').toInt() ~/ 2;
    if (visible.length <= 2 * half) return visible;
    return [
      for (var i = half; i < visible.length - half; i++)
        median(visible.sublist(i - half, i + half + 1)),
    ];
  }

  /// After the last airborne image, the knees never bend below landing_knee_min.
  bool _stiffLanding(List<Features> rep) {
    if (rep.isEmpty) return false;
    final scale = torsoPx(rep.last); // one for the whole repetition
    final ankles = [
      for (final f in rep)
        if (anklePx(f) case final a?) a / scale else null,
    ];
    final ground = ankles.nonNulls.firstOrNull;
    if (ground == null) return false;
    final flight = thresholds.value('jump_squat', 'flight_rise');
    var last = -1;
    for (var i = 0; i < ankles.length; i++) {
      final ankle = ankles[i];
      if (ankle != null && ground - ankle > flight) last = i;
    }
    if (last < 0) return false;
    final landing = _series([
      for (final f in rep.sublist(last + 1)) countingAngle(f, 'knee'),
    ]);
    return landing.isNotEmpty &&
        landing.reduce(math.min) >
            thresholds.value('jump_squat', 'landing_knee_min');
  }
}
