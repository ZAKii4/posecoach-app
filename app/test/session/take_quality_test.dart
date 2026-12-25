// Lab take diagnostic, consent tied to the pseudonym, atomic writes, verdict card.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/take_quality.dart';
import 'package:posecoach/ui/take_card.dart';

import 'session_controller_test.dart' show frameOf;

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );
  final frames = <PoseFrame>[
    for (final row
        in ((fixture['scenarios'] as Map)['squat'] as Map)['frames'] as List)
      ?frameOf(row[1] as List, row[0] as int, fixture),
  ];

  test('the squat fixture (10 img/s): rate, skeleton share, live count', () {
    final d = diagnoseTake(
      frames,
      thresholds,
      exercise: 'squat',
      view: 'profil',
      expectedReps: 2,
    );
    expect(d.counted, 2);
    expect(d.fps, closeTo(10, 0.5));
    // 78 % of the fixture images show the whole skeleton: above the 70 % rule.
    expect(d.completeShare, closeTo(0.783, 0.001));
    // The real limit (20 img/s) refuses this slow fixture, and only for its rate...
    expect(d.problems.single, startsWith('Cadence'));
    // ...a limit under 10 img/s accepts it.
    final relaxed = jsonDecode(
      File('assets/thresholds.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    (relaxed['import'] as Map<String, dynamic>)['min_fps'] = 8;
    final ok = diagnoseTake(
      frames,
      Thresholds.parse(jsonEncode(relaxed)),
      exercise: 'squat',
      view: 'profil',
      expectedReps: 2,
    );
    expect(ok.valid, isTrue, reason: ok.problems.join('; '));
  });

  test('a wrong announced count, a low rate or a lost person say why', () {
    final wrong = diagnoseTake(
      frames,
      thresholds,
      exercise: 'squat',
      view: 'profil',
      expectedReps: 3,
    );
    expect(wrong.valid, isFalse);
    expect(wrong.problems.last, contains('3 annoncées'));
    final slow = diagnoseTake(
      [for (var i = 0; i < frames.length; i += 4) frames[i]],
      thresholds,
      exercise: 'squat',
      view: 'profil',
    );
    expect(slow.problems.any((p) => p.startsWith('Cadence')), isTrue);
    final lost = diagnoseTake(
      frames,
      thresholds,
      exercise: 'squat',
      view: 'profil',
      missed: frames.length,
    );
    expect(lost.problems.any((p) => p.startsWith('Squelette complet')), isTrue);
    final empty = diagnoseTake(
      const [],
      thresholds,
      exercise: 'squat',
      view: 'profil',
    );
    expect(empty.valid, isFalse);
  });

  test('renaming the volunteer withdraws the consent', () {
    expect(
      consentAfterEdit(consent: true, consentedFor: 's01', pseudonym: 's01'),
      isTrue,
    );
    expect(
      consentAfterEdit(consent: true, consentedFor: 's01', pseudonym: 's02'),
      isFalse,
    );
    expect(
      consentAfterEdit(consent: false, consentedFor: 's01', pseudonym: 's01'),
      isFalse,
    );
  });

  test('atomic write leaves no temporary file', () async {
    final dir = await Directory.systemTemp.createTemp('take');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/rec.csv');
    await writeAtomically(file, 'a,b\n');
    await writeAtomically(file, 'c,d\n');
    expect(file.readAsStringSync(), 'c,d\n');
    expect(File('${file.path}.tmp').existsSync(), isFalse);
  });

  for (final size in const [Size(375, 667), Size(430, 932)]) {
    testWidgets('verdict card at ${size.width.round()} px', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final bad = diagnoseTake(
        frames,
        thresholds,
        exercise: 'squat',
        view: 'profil',
        expectedReps: 5,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TakeDiagnosticCard(
              diagnostic: bad,
              name: 'rec_20261224_s01_squat_profil_mlkit.csv',
            ),
          ),
        ),
      );
      expect(find.text('À refaire'), findsOneWidget);
      expect(find.textContaining('5 annoncées'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  test(
    'live completeness: sliding window, lost person counts as incomplete',
    () {
      final live = LiveCompleteness(thresholds); // lab.live_window_s = 2
      final f = frames.firstWhere(
        (x) =>
            diagnoseTake(
              [x, x],
              thresholds,
              exercise: 'squat',
              view: 'profil',
            ).completeShare ==
            1,
      );
      expect(live.add(0, f), 1);
      expect(live.add(500000, null), 0.5);
      expect(live.add(1000000, f), closeTo(2 / 3, 1e-9));
      // 2.5 s: the samples at 0 and 0.5 s have left the 2 s window.
      expect(live.add(2500000, f), 1);
      live.reset();
      expect(live.add(3000000, null), 0);
    },
  );

  test(
    'a take without repetitions (fall, rest…) is judged without counting',
    () {
      for (final exercise in ['fall', 'rest', 'sit', 'lie_down', 'bend']) {
        final d = diagnoseTake(
          frames,
          thresholds,
          exercise: exercise,
          view: 'profil',
          expectedReps: 3,
        );
        expect(d.counted, isNull, reason: exercise);
        expect(d.problems.any((p) => p.contains('annoncées')), isFalse);
      }
    },
  );

  testWidgets('verdict card: no count line for a fall take; replay button', (
    tester,
  ) async {
    var replays = 0;
    final fall = diagnoseTake(
      frames,
      thresholds,
      exercise: 'fall',
      view: 'profil',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TakeDiagnosticCard(diagnostic: fall, onReplay: () => replays++),
        ),
      ),
    );
    expect(find.textContaining('rép. comptées'), findsNothing);
    await tester.tap(find.text('Rejouer dans le coach'));
    expect(replays, 1);
  });

  test('emergency save: on background only, not on a passing inactive', () {
    expect(leavesForeground(AppLifecycleState.inactive), isFalse);
    expect(leavesForeground(AppLifecycleState.resumed), isFalse);
    expect(leavesForeground(AppLifecycleState.hidden), isTrue);
    expect(leavesForeground(AppLifecycleState.paused), isTrue);
  });

  test('takes of the day per exercise, from the file names', () {
    final counts = takesOn([
      'rec_20261224_s01_squat_profil_mlkit.csv',
      'rec_20261224_s01_squat_profil_mlkit.json', // context, not a take
      'rec_20261224_s02_squat_profil_mlkit_2.csv',
      'rec_20261224_s01_jump_squat_profil_mlkit.csv', // not "jump"
      'rec_20261224_s03_lie_down_face_mlkit.csv',
      'rec_20261223_s01_dips_profil_mlkit.csv', // yesterday
      'rec_20261224_s01_yoga_profil_mlkit.csv', // unknown exercise
      'history.jsonl',
    ], DateTime(2026, 12, 24, 15));
    expect(counts, {'squat': 2, 'jump_squat': 1, 'lie_down': 1});
  });
}
