// Zero overflow: every main screen on a small (iPhone SE, 375×667) and a large
// (iPhone Pro Max, 430×932) phone.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/camera/pose_camera.dart';
import 'package:posecoach/coaching/demo.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/circuit.dart';
import 'package:posecoach/session/emergency_contact.dart';
import 'package:posecoach/session/frame_source.dart';
import 'package:posecoach/session/history.dart';
import 'package:posecoach/session/settings.dart';
import 'package:posecoach/ui/circuit_screen.dart';
import 'package:posecoach/ui/demo_screen.dart';
import 'package:posecoach/ui/fall_lab_screen.dart';
import 'package:posecoach/ui/history_screen.dart';
import 'package:posecoach/ui/home_screen.dart';
import 'package:posecoach/ui/jury_screen.dart';
import 'package:posecoach/ui/onboarding_screen.dart';
import 'package:posecoach/ui/performance_test_screen.dart';
import 'package:posecoach/session/session_controller.dart';
import 'package:posecoach/ui/review_screen.dart';
import 'package:posecoach/ui/session_screen.dart';
import 'package:posecoach/ui/settings_screen.dart';
import 'package:posecoach/ui/summary_screen.dart';
import 'package:posecoach/ui/surveillance_screen.dart';
import 'package:posecoach/ui/test_progress_screen.dart';
import 'package:posecoach/ui/theme.dart';

import 'test_progress_test.dart' show MemoryTests, sampleTests;

final thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

class _Idle implements FrameSource {
  final _c = StreamController<PoseSample>();
  @override
  Stream<PoseSample> get samples => _c.stream;
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async => _c.close();
  @override
  Widget preview(Widget skeleton) => skeleton;
}

class _Store implements HistoryStore {
  _Store(this.entries);
  final List<HistoryEntry> entries;
  @override
  Future<List<HistoryEntry>> load() async => List.of(entries);
  @override
  Future<void> add(HistoryEntry entry) async => entries.add(entry);
}

void main() {
  final now = DateTime.now();
  final history = [
    for (var d = 0; d < 4; d++)
      HistoryEntry(
        date: DateTime(now.year, now.month, now.day - d, 9),
        exercise: d.isEven ? 'squat' : 'jump_squat',
        view: 'profil',
        counted: 8 + d,
        attempts: 9 + d,
        seconds: 60,
        meanScore: 80.0 + d,
        meanRangeDeg: 110,
        bestJumpM: d.isOdd ? 0.28 : null,
        maxLossPct: 12,
        mainError: d == 1 ? 'depth' : null,
      ),
  ];
  final screens = <String, Widget Function()>{
    'home (history)': () => HomeScreen(
      thresholds: thresholds,
      history: _Store(history),
      settings: MemorySettingsStore(),
      contacts: MemoryContactStore(),
    ),
    'history': () =>
        HistoryScreen(store: _Store(history), thresholds: thresholds),
    'settings': () => SettingsScreen(
      thresholds: thresholds,
      store: MemorySettingsStore(),
      contacts: MemoryContactStore(),
    ),
    'onboarding': () => OnboardingScreen(onDone: () {}),
    'circuit picker': () => CircuitPickerScreen(
      thresholds: thresholds,
      open: (_) {},
      onCustom: () {},
    ),
    'circuit': () => CircuitScreen(
      circuit: Circuit.all(thresholds).first,
      thresholds: thresholds,
      sessionBuilder: (step, view, done) => const Placeholder(),
    ),
    'demo': () => DemoScreen(exercise: 'squat', thresholds: thresholds),
    'surveillance': () => SurveillanceScreen(
      thresholds: thresholds,
      source: _Idle(),
      contacts: MemoryContactStore(),
    ),
    'chair stand': () => PerformanceTestScreen(
      test: PerformanceTest.values.first,
      thresholds: thresholds,
      source: _Idle(),
    ),
    'live session': () => SessionScreen(
      thresholds: thresholds,
      exercise: 'squat',
      view: 'profil',
      source: _Idle(),
      plan: const WorkoutPlan(targetReps: 5, sets: 3, restS: 60),
    ),
    'bilan': () {
      final c = SessionController(
        thresholds,
        exercise: 'squat',
        view: 'profil',
      );
      for (final f in demoFrames('squat', thresholds)) {
        c.process(f, f.t);
      }
      return SummaryScreen(
        summary: c.summary(),
        review: c.review(),
        thresholds: thresholds,
        trace: c.trace,
        reps: c.reps,
        previous: history,
      );
    },
    'test follow-up': () => TestProgressScreen(
      store: MemoryTests(sampleTests()),
      thresholds: thresholds,
    ),
    'fall explanation': () => FallLabScreen(thresholds: thresholds),
    'review with a reference': () {
      final c = SessionController(
        thresholds,
        exercise: 'squat',
        view: 'profil',
      );
      for (final f in demoFrames('squat', thresholds)) {
        c.process(f, f.t);
      }
      final clip = c.review().best!;
      return ReviewScreen(
        clip: clip,
        reference: clip,
        title: 'Revue',
        thresholds: thresholds,
        exercise: 'squat',
      );
    },
    'jury (no recording)': () => JuryScreen(
      thresholds: thresholds,
      folder: Directory.systemTemp.createTempSync('jury'),
    ),
  };
  for (final size in const [
    Size(375, 667),
    Size(430, 932),
    Size(667, 375),
    Size(932, 430),
  ]) {
    for (final entry in screens.entries) {
      testWidgets(
        '${entry.key} fits ${size.width.round()}×${size.height.round()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MaterialApp(theme: Studio.theme(), home: entry.value()),
          );
          for (var i = 0; i < 10; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 5));
        },
      );
    }
  }
  test('demo frames exist for the three exercises', () {
    for (final e in ['squat', 'dips', 'jump_squat']) {
      expect(demoFrames(e, thresholds), isNotEmpty);
    }
  });

  testWidgets(
    'empty states: an empty surveillance log, a jury without recording',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SurveillanceScreen(thresholds: thresholds, source: _Idle()),
        ),
      );
      await tester.pump();
      await tester.ensureVisible(find.textContaining('Journal ('));
      await tester.tap(find.textContaining('Journal ('));
      await tester.pumpAndSettle();
      expect(find.textContaining('Rien à signaler'), findsOneWidget);
      await tester.pumpWidget(
        MaterialApp(
          home: JuryScreen(
            thresholds: thresholds,
            folder: Directory.systemTemp.createTempSync('jury'),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Aucun enregistrement'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    },
  );

  for (final entry in screens.entries) {
    testWidgets('${entry.key} meets the iOS accessibility guidelines', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: Studio.theme(), home: entry.value()),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      handle.dispose();
    });
  }

  for (final (size, scale) in const [
    (Size(375, 667), 1.5),
    (Size(375, 667), 2.0),
    (Size(667, 375), 1.5),
    (Size(667, 375), 2.0),
  ]) {
    final shape = '${size.width.round()}×${size.height.round()}';
    for (final entry in screens.entries) {
      testWidgets('${entry.key} fits $shape with text ×$scale', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          MaterialApp(theme: Studio.theme(), home: entry.value()),
        );
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
      });
    }
  }

  testWidgets(
    'demo: the target is shown reached at the bottom of the movement',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: DemoScreen(exercise: 'squat', thresholds: thresholds),
        ),
      );
      var reached = false;
      for (var i = 0; i < 80 && !reached; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        reached = find.textContaining('cible atteinte').evaluate().isNotEmpty;
      }
      expect(reached, isTrue);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
