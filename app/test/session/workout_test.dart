// Lot 1, F3 and F4: strict counting, sets, rest and streaks, on the Python squat fixture
// (3 attempts: #1 counted with "trunk" seen from the side, #2 not counted, #3 counted clean).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/performance.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/session_controller.dart';

import 'session_controller_test.dart' show frameOf;

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );
  final frames =
      ((fixture['scenarios'] as Map)['squat'] as Map)['frames'] as List;
  final length = (frames.last[0] as int) - (frames.first[0] as int);

  /// Plays the squat scenario [times] times, 2 s apart; returns the last update.
  SessionUpdate play(SessionController c, {int times = 1, int from = 0}) {
    late SessionUpdate last;
    for (var k = from; k < from + times; k++) {
      final shift = k * (length + 2000000);
      for (final row in frames) {
        final t = (row[0] as int) + shift;
        last = c.process(frameOf(row[1] as List, t, fixture), t);
      }
    }
    return last;
  }

  test('without a plan nothing changes: every counted attempt counts', () {
    final c = SessionController(thresholds, exercise: 'squat', view: 'profil');
    expect(play(c).count, 2);
    expect(c.summary().counted, 2);
    expect(c.summary().strict, isFalse);
  });

  test('strict: an attempt with a posture error does not count', () {
    final side = SessionController(
      thresholds,
      exercise: 'squat',
      view: 'profil',
      plan: const WorkoutPlan(strict: true),
    );
    expect(play(side).count, 1); // #1 has "trunk" from the side
    expect(side.summary().counted, 1);
    expect(side.summary().strict, isTrue);
    final front = SessionController(
      thresholds,
      exercise: 'squat',
      view: 'face',
      plan: const WorkoutPlan(strict: true),
    );
    expect(play(front).count, 2); // no rule fires from the front
  });

  test(
    'a set ends at its target, rest counts nothing, then the next set starts',
    () {
      final c = SessionController(
        thresholds,
        exercise: 'squat',
        view: 'profil',
        plan: const WorkoutPlan(targetReps: 2, sets: 2, restS: 1),
      );
      final first = play(c);
      expect(first.set.index, 1);
      expect(first.set.completed, [2]);
      expect(
        first.set.restRemainingS,
        isNotNull,
      ); // resting at the end of the scenario
      final second = play(c, from: 1);
      expect(second.set.completed, [2, 2]);
      expect(second.set.done, isTrue);
      expect(second.count, 4);
      final summary = c.summary();
      expect(summary.setCounts, [2, 2]);
      expect(summary.bestStreak, 2);
      expect(summary.targetReps, 2);
    },
  );

  test('skipping the rest starts the next set at the next image', () {
    final c = SessionController(
      thresholds,
      exercise: 'squat',
      view: 'profil',
      plan: const WorkoutPlan(targetReps: 2, sets: 2, restS: 60),
    );
    final first = play(c);
    expect(first.set.restRemainingS, isNotNull);
    final end = frames.last[0] as int;
    final resting = c.process(null, end + 1000);
    expect(
      resting.set.restRemainingS,
      greaterThan(50),
    ); // well inside the 60 s rest
    c.skipRest(end + 1000);
    final next = c.process(null, end + 2000);
    expect(next.set.index, 2);
    expect(next.set.restRemainingS, isNull);
  });

  test('extending the rest adds exactly that many seconds; no effect outside a rest', () {
    final c = SessionController(
      thresholds,
      exercise: 'squat',
      view: 'profil',
      plan: const WorkoutPlan(targetReps: 2, sets: 2, restS: 60),
    );
    c.extendRest(15); // not resting yet: ignored
    play(c);
    final end = frames.last[0] as int;
    final before = c.process(null, end + 1000).set.restRemainingS!;
    c.extendRest(15);
    final after = c.process(null, end + 1000).set.restRemainingS!;
    expect(after - before, closeTo(15, 1e-9));
  });

  test('ending a set early breaks the streak; a finished workout counts nothing more', () {
    final c = SessionController(
      thresholds,
      exercise: 'squat',
      view: 'profil',
      plan: const WorkoutPlan(targetReps: 5, sets: 2, restS: 0),
    );
    final end = play(c);
    expect(end.set.count, 2);
    c.endSet(frames.last[0] as int);
    final after = play(c, from: 1);
    expect(after.set.index, 2);
    expect(after.set.count, 2);
    c.endSet(2 * (length + 2000000) - 1);
    expect(c.summary().setCounts, [2, 2]);
    expect(c.summary().bestStreak, 0);
    final done = play(c, from: 2);
    expect(done.set.done, isTrue);
    expect(done.count, 4);
  });

  test(
    'a slow phone switches the posture rules off and suspends strict mode (F8)',
    () {
      // One image in two of the 10 images/s scenario: 5 images/s, below min_form_fps (9).
      final c = SessionController(
        thresholds,
        exercise: 'squat',
        view: 'profil',
        plan: const WorkoutPlan(strict: true),
      );
      late SessionUpdate last;
      for (var i = 0; i < frames.length; i += 2) {
        final t = frames[i][0] as int;
        last = c.process(frameOf(frames[i][1] as List, t, fixture), t);
      }
      expect(last.performance, isNot(Performance.normal));
      expect(last.fps, closeTo(5, 0.5));
      final late = c.reps.where((r) => !r.formChecked);
      expect(late, isNotEmpty);
      for (final rep in late) {
        expect(
          rep.errors.where((e) => e == 'trunk' || e == 'knees_in'),
          isEmpty,
        );
      }
      expect(c.summary().uncheckedReps, late.length);
    },
  );

  test('at the 10 images/s of the scenarios, nothing is switched off', () {
    final c = SessionController(thresholds, exercise: 'squat', view: 'profil');
    expect(play(c).performance, Performance.normal);
    expect(c.reps.every((r) => r.formChecked), isTrue);
  });
}
