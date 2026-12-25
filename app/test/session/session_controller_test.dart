// The controller must give the same repetitions and codes as the modules it assembles,
// checked on the Python fixtures (`lab/eval/make_parity_fixtures.py`).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/fall/fall_detector.dart';
import 'package:posecoach/session/session_controller.dart';
import 'package:posecoach/session/surveillance_controller.dart';

PoseFrame? frameOf(List points, int t, Map fixture) => points.isEmpty
    ? null
    : PoseFrame(
        t,
        [
          for (final p in points)
            Landmark(
              (p[0] as num).toDouble(),
              (p[1] as num).toDouble(),
              0,
              (p[2] as num).toDouble(),
            ),
        ],
        fixture['width'] as int,
        fixture['height'] as int,
      );

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );
  final scenarios = fixture['scenarios'] as Map;

  test('the detected view follows the Python detector', () {
    final scenario = scenarios['squat'] as Map;
    final controller = SessionController(
      thresholds,
      exercise: 'squat',
      view: 'profil',
    );
    final frames = scenario['frames'] as List;
    final wantView = (scenario['expected'] as Map)['view'] as List;
    for (var i = 0; i < frames.length; i++) {
      final t = frames[i][0] as int;
      final update = controller.process(
        frameOf(frames[i][1] as List, t, fixture),
        t,
      );
      if (wantView[i] != null) {
        expect(update.detectedView, wantView[i][1], reason: 'image $i');
      }
    }
  });

  test('jump squat: heights and best jump match Python', () {
    final scenario = scenarios['jump_squat'] as Map;
    final controller = SessionController(
      thresholds,
      exercise: 'jump_squat',
      view: 'profil',
    );
    for (final row in scenario['frames'] as List) {
      final t = row[0] as int;
      controller.process(frameOf(row[1] as List, t, fixture), t);
    }
    final want = ((scenario['expected'] as Map)['reps'] as List)
        .map((r) => (r as Map)['jump'])
        .toList();
    expect(controller.reps.length, want.length);
    for (var i = 0; i < want.length; i++) {
      expect(
        controller.reps[i].jump!.heightM,
        closeTo(want[i]['height_m'] as num, 1e-6),
      );
    }
    final best = want
        .map((j) => j['height_m'] as double)
        .reduce((a, b) => a > b ? a : b);
    expect(controller.summary().bestJumpM, closeTo(best, 1e-6));
  });

  test('squat: tempo of each rep, and the mean over counted reps only', () {
    final scenario = scenarios['squat'] as Map;
    final controller = SessionController(
      thresholds,
      exercise: 'squat',
      view: 'profil',
    );
    for (final row in scenario['frames'] as List) {
      final t = row[0] as int;
      controller.process(frameOf(row[1] as List, t, fixture), t);
    }
    final want = [
      for (final r in (scenario['expected'] as Map)['reps'] as List)
        (r as Map)['tempo'] as List,
    ];
    for (var i = 0; i < want.length; i++) {
      expect(
        controller.reps[i].tempo!.rangeDeg,
        closeTo(want[i][4] as num, 1e-6),
      );
    }
    final counted = [
      for (var i = 0; i < want.length; i++)
        if (controller.reps[i].counted) want[i][4] as num,
    ];
    final mean = counted.reduce((a, b) => a + b) / counted.length;
    expect(controller.summary().meanTempo!.rangeDeg, closeTo(mean, 1e-6));
  });

  test(
    'squat: shoulder paths follow Python and are drawn after a rep (F5)',
    () {
      final scenario = scenarios['squat'] as Map;
      final controller = SessionController(
        thresholds,
        exercise: 'squat',
        view: 'profil',
      );
      final trails = <List<(double, double)>?>[];
      for (final row in scenario['frames'] as List) {
        final t = row[0] as int;
        trails.add(
          controller.process(frameOf(row[1] as List, t, fixture), t).trail,
        );
      }
      final want = [
        for (final r in (scenario['expected'] as Map)['reps'] as List)
          ((r as Map)['paths'] as Map)['shoulder'] as List,
      ];
      for (var i = 0; i < want.length; i++) {
        final path = controller.reps[i].paths!.shoulder!;
        expect(path.horizontal, closeTo(want[i][0] as num, 1e-6));
        expect(path.points.length, want[i][3]);
      }
      expect(
        trails.first,
        isNull,
      ); // nothing to draw before the first repetition
      final drawn = trails.whereType<List<(double, double)>>().last;
      expect(drawn.length, want.last[3]);
      for (final (x, y) in drawn) {
        expect(x, inInclusiveRange(0, 1));
        expect(y, inInclusiveRange(0, 1));
      }
      final counted = [
        for (var i = 0; i < want.length; i++)
          if (controller.reps[i].counted) want[i][2] as num,
      ];
      expect(
        controller.summary().meanShoulderRatio,
        closeTo(counted.reduce((a, b) => a + b) / counted.length, 1e-6),
      );
    },
  );

  test('squat: two counted reps are too few to score regularity', () {
    final scenario = scenarios['squat'] as Map;
    final controller = SessionController(
      thresholds,
      exercise: 'squat',
      view: 'profil',
    );
    for (final row in scenario['frames'] as List) {
      final t = row[0] as int;
      controller.process(frameOf(row[1] as List, t, fixture), t);
    }
    // 3 attempts, 2 counted: the uncounted one is ignored and no reference exists yet.
    expect(controller.reps.map((r) => r.quality), everyElement(isNull));
    expect(controller.summary().meanRegularity, isNull);
  });

  test(
    'ghost: none before a clean rep, then 33 placed points in the image',
    () {
      final scenario = scenarios['squat'] as Map;
      final controller = SessionController(
        thresholds,
        exercise: 'squat',
        view: 'profil',
      );
      var sawBefore = false, sawAfter = false;
      for (final row in scenario['frames'] as List) {
        final t = row[0] as int;
        final update = controller.process(
          frameOf(row[1] as List, t, fixture),
          t,
        );
        if (controller.reps.isEmpty) {
          expect(update.ghost, isNull);
          sawBefore = true;
        } else if (update.ghost != null) {
          expect(update.ghost!.length, 33);
          final visible = update.ghost!.whereType<(double, double)>();
          expect(visible, isNotEmpty);
          for (final (x, y) in visible) {
            expect(x, inInclusiveRange(-0.5, 1.5));
            expect(y, inInclusiveRange(-0.5, 1.5));
          }
          sawAfter = true;
        }
      }
      expect(sawBefore && sawAfter, isTrue);
    },
  );

  for (final exercise in const ['squat', 'dips', 'jump_squat']) {
    for (final view in const ['profil', 'face']) {
      test('$exercise ($view): reps and error codes match Python', () {
        final scenario = scenarios[exercise] as Map;
        final controller = SessionController(
          thresholds,
          exercise: exercise,
          view: view,
        );
        for (final row in scenario['frames'] as List) {
          final t = row[0] as int;
          controller.process(frameOf(row[1] as List, t, fixture), t);
        }
        final want = (scenario['expected'] as Map)['reps'] as List;
        expect(controller.reps.length, want.length);
        for (var i = 0; i < want.length; i++) {
          final rep = controller.reps[i], w = want[i] as Map;
          expect(rep.counted, w['counted']);
          final expectedCodes = <String>{
            ...(w['errors'] as List).cast<String>(),
            ...((w['form'] as Map)[view] as List).cast<String>(),
          };
          expect(rep.errors.toSet(), expectedCodes, reason: 'rep $i');
        }
        expect(
          controller.summary().counted,
          want.where((w) => w['counted'] == true).length,
        );
      });
    }
  }

  test('the summary names the most frequent error and the duration', () {
    final scenario = scenarios['squat'] as Map;
    final controller = SessionController(
      thresholds,
      exercise: 'squat',
      view: 'profil',
    );
    for (final row in scenario['frames'] as List) {
      final t = row[0] as int;
      controller.process(frameOf(row[1] as List, t, fixture), t);
    }
    final summary = controller.summary();
    expect(summary.attempts, controller.reps.length);
    expect(
      summary.mainError,
      isNotNull,
    ); // the fixture squat has a shallow and a leaning rep
    expect(summary.seconds, greaterThan(0));
  });

  test('an image without a skeleton keeps the count and says so', () {
    final controller = SessionController(
      thresholds,
      exercise: 'squat',
      view: 'profil',
    );
    final update = controller.process(null, 1000);
    expect((update.count, update.posed, update.rep), (0, false, null));
  });

  test('surveillance: still on the floor ends in an alert, with a falling countdown', () {
    final controller = SurveillanceController(thresholds);
    final seconds = <double>[];
    var alerted = false;
    for (final row in (scenarios['fall_still'] as Map)['frames'] as List) {
      final t = row[0] as int;
      final update = controller.process(frameOf(row[1] as List, t, fixture), t);
      if (update.secondsLeft != null) seconds.add(update.secondsLeft!);
      alerted |= update.alerting;
    }
    expect(alerted, isTrue);
    expect(seconds.isNotEmpty, isTrue);
    expect(seconds.first, greaterThan(seconds.last));
    expect(seconds.every((s) => s >= 0), isTrue);
  });

  test(
    'surveillance: a hidden body has a longer countdown, never stuck at 0',
    () {
      final controller = SurveillanceController(thresholds);
      final waiting = <double>[];
      var alerted = false;
      for (final row in (scenarios['fall_lost'] as Map)['frames'] as List) {
        final t = row[0] as int;
        final points = row[1] as List;
        final update = controller.process(
          points.isEmpty ? null : frameOf(points, t, fixture),
          t,
        );
        alerted |= update.alerting;
        if (points.isEmpty && !alerted) waiting.add(update.secondsLeft!);
      }
      expect(alerted, isTrue);
      expect(waiting.first, greaterThan(9));
      expect(waiting.where((s) => s == 0).length, lessThanOrEqualTo(1));
    },
  );

  test('surveillance: a fall whose descent was not seen raises the alert', () {
    final controller = SurveillanceController(thresholds);
    var alerted = false;
    for (final row in (scenarios['fall_hidden'] as Map)['frames'] as List) {
      final t = row[0] as int;
      final points = row[1] as List;
      alerted |= controller
          .process(points.isEmpty ? null : frameOf(points, t, fixture), t)
          .alerting;
    }
    expect(alerted, isTrue);
  });

  test(
    'surveillance: getting up cancels, and dismiss restarts the detector',
    () {
      final controller = SurveillanceController(thresholds);
      var alerted = false;
      for (final row
          in (scenarios['fall_recovered'] as Map)['frames'] as List) {
        final t = row[0] as int;
        alerted |= controller
            .process(frameOf(row[1] as List, t, fixture), t)
            .alerting;
      }
      expect(alerted, isFalse);
      controller.dismiss();
      expect(controller.process(null, 10).state, FallState.normal);
    },
  );

  test('each rep gets a composite score; the summary averages counted reps (A5)', () {
    final scenario = scenarios['squat'] as Map;
    final controller = SessionController(
      thresholds,
      exercise: 'squat',
      view: 'profil',
    );
    for (final row in scenario['frames'] as List) {
      final t = row[0] as int;
      controller.process(frameOf(row[1] as List, t, fixture), t);
    }
    for (final rep in controller.reps) {
      final score = rep.score!;
      expect(score.total, inInclusiveRange(0, 100));
      expect(score.symmetry, isNull); // profile view: no symmetry score
    }
    // The uncounted shallow attempt scores below the counted ones on amplitude.
    final shallow = controller.reps.firstWhere((r) => !r.counted);
    final counted = controller.reps.where((r) => r.counted);
    for (final r in counted) {
      expect(r.score!.amplitude!, greaterThan(shallow.score!.amplitude!));
    }
    final mean = controller.summary().meanScore!;
    final totals = [for (final r in counted) r.score!.total!];
    expect(
      mean.total,
      closeTo(totals.reduce((a, b) => a + b) / totals.length, 1e-9),
    );
  });
}
