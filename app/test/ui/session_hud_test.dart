// Immersive session HUD: VBT zones, camera-angle advice, active rest, two phone sizes.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/camera/pose_camera.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/platform/voice.dart';
import 'package:posecoach/session/frame_source.dart';
import 'package:posecoach/session/history.dart';
import 'package:posecoach/session/session_controller.dart';
import 'package:posecoach/session/settings.dart';
import 'package:posecoach/ui/session_hud.dart';
import 'package:posecoach/ui/session_screen.dart';
import 'package:posecoach/ui/theme.dart';

final thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

class _Manual implements FrameSource {
  final controller = StreamController<PoseSample>();
  @override
  Stream<PoseSample> get samples => controller.stream;
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async {}
  @override
  Widget preview(Widget skeleton) => skeleton;
}

class _Voice implements Voice {
  final said = <String>[];
  int stops = 0;
  @override
  Future<void> speak(String sentence) async => said.add(sentence);
  @override
  Future<void> stop() async => stops++;
}

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map;
  final frames = [
    for (final row
        in ((fixture['scenarios'] as Map)['squat'] as Map)['frames'] as List)
      (
        row[0] as int,
        (row[1] as List).isEmpty
            ? null
            : PoseFrame(
                row[0] as int,
                [
                  for (final p in row[1] as List)
                    Landmark(
                      (p[0] as num).toDouble(),
                      (p[1] as num).toDouble(),
                      0,
                      (p[2] as num).toDouble(),
                    ),
                ],
                fixture['width'] as int,
                fixture['height'] as int,
              ),
      ),
  ];

  PoseSample sample((int, PoseFrame?) row) => PoseSample(
    t: row.$1,
    frame: row.$2,
    inferenceMicros: 0,
    width: 480,
    height: 640,
  );

  test('VBT zones follow the fatigue limits of the config', () {
    final warn = thresholds.value('fatigue', 'vl_warn_pct');
    final alert = thresholds.value('fatigue', 'vl_alert_pct');
    expect(vbtZone(0, thresholds), VbtZone.explosive);
    expect(vbtZone(warn - 0.1, thresholds), VbtZone.explosive);
    expect(vbtZone(warn, thresholds), VbtZone.slowing);
    expect(vbtZone(alert, thresholds), VbtZone.fatigue);
    expect(vbtColour(VbtZone.fatigue), Studio.bad);
  });

  test('camera advice: wrong view first, then an oblique phone (D2)', () {
    expect(cameraAdvice('profil', 'profil', false), isNull);
    expect(cameraAdvice('profil', null, false), isNull);
    expect(cameraAdvice('profil', 'face', false), contains('de face'));
    expect(cameraAdvice('profil', null, true), contains('plus de profil'));
    expect(cameraAdvice('face', null, true), contains('face au téléphone'));
  });

  testWidgets('VBT bar: speed, loss and its colour', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VbtBar(
            speed: 160,
            best: 200,
            lossPct: 20,
            thresholds: thresholds,
          ),
        ),
      ),
    );
    expect(find.text('160 °/s'), findsOneWidget);
    expect(find.text('−20 % vs meilleure'), findsOneWidget);
    expect(tester.widget<Text>(find.text('160 °/s')).style?.color, Studio.warn);
  });

  for (final size in const [Size(375, 667), Size(430, 932)]) {
    testWidgets('active rest overlay fits ${size.width.round()} px and skips', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var skipped = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: Scaffold(
            body: RestOverlay(
              remainingS: 41.2,
              totalS: 60,
              finishedSet: 1,
              finishedCount: 8,
              nextSet: 2,
              sets: 3,
              target: 8,
              onSkip: () => skipped++,
            ),
          ),
        ),
      );
      expect(find.text('Repos : 42 s'), findsOneWidget);
      expect(find.text('Série 1 terminée : 8 répétitions'), findsOneWidget);
      expect(find.text('Prochaine : série 2 / 3 · objectif 8'), findsOneWidget);
      await tester.tap(find.text('Passer le repos'));
      expect(skipped, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'immersive session HUD at ${size.width.round()}×${size.height.round()}: '
      'no overflow, rest, skip, mute, HUD side',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final source = _Manual();
        final voice = _Voice();
        await tester.pumpWidget(
          MaterialApp(
            theme: Studio.theme(),
            home: SessionScreen(
              thresholds: thresholds,
              exercise: 'squat',
              view: 'profil',
              source: source,
              voice: voice,
              plan: const WorkoutPlan(targetReps: 2, sets: 2, restS: 60),
            ),
          ),
        );
        expect(find.text('0 / 2'), findsOneWidget);
        expect(find.text('Série 1 / 2'), findsOneWidget);
        for (final row in frames) {
          source.controller.add(sample(row));
          await tester.pump(const Duration(milliseconds: 5));
        }
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        // One bead per repetition of the set, read out by VoiceOver.
        expect(
          find.bySemanticsLabel(
            RegExp(r'^Répétitions de la série : 2 comptées'),
          ),
          findsOneWidget,
        );
        // Two repetitions reach the target: the active rest screen takes over.
        expect(find.text('Passer le repos'), findsOneWidget);
        expect(find.textContaining('Série 1 terminée'), findsOneWidget);
        expect(find.textContaining('VITESSE'), findsOneWidget);
        // "+15 s": the countdown jumps by the configured extension.
        final restBefore = find.textContaining('Repos : ');
        final shown = (tester.widget<Text>(restBefore.first).data ?? '');
        final secondsBefore = int.parse(
          RegExp(r'(\d+) s').firstMatch(shown)!.group(1)!,
        );
        await tester.tap(find.text('+15 s'));
        source.controller.add(sample((frames.last.$1 + 10000, null)));
        await tester.pump(const Duration(milliseconds: 100));
        final shownAfter = tester
            .widget<Text>(find.textContaining('Repos : ').first)
            .data!;
        final secondsAfter = int.parse(
          RegExp(r'(\d+) s').firstMatch(shownAfter)!.group(1)!,
        );
        expect(secondsAfter - secondsBefore, inInclusiveRange(14, 15));
        await tester.tap(find.text('Passer le repos'));
        source.controller.add(sample((frames.last.$1 + 50000, null)));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Passer le repos'), findsNothing);
        expect(find.text('Série 2 / 2'), findsOneWidget);
        // No skeleton in that image: the dock says the person is lost (not "detected").
        expect(find.textContaining('Personne non détectée'), findsOneWidget);
        // Mute: nothing is spoken any more.
        await tester.tap(find.text('Voix'));
        await tester.pump();
        final before = voice.said.length;
        await tester.tap(find.text('HUD gauche'));
        await tester.pump();
        expect(find.text('HUD droite'), findsOneWidget);
        await tester.tap(find.text('Terminer'));
        await tester.pump();
        expect(voice.said.length, before);
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 3));
      },
    );
  }

  testWidgets('rep beads: colour by score, hollow when refused, last 12 kept', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RepBeads(
            beads: [
              for (var i = 0; i < 14; i++) (i != 3, i.isEven ? 90.0 : 40.0),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final boxes = tester
        .widgetList<Container>(find.byType(Container))
        .map((c) => c.decoration as BoxDecoration?)
        .whereType<BoxDecoration>()
        .toList();
    expect(boxes, hasLength(12));
    expect(boxes.first.color, Studio.good); // i = 2: 90
    expect(boxes[1].color, isNull); // i = 3: refused, hollow...
    expect((boxes[1].border! as Border).top.color, Studio.bad); // ...red ring
    expect(boxes[3].color, Studio.bad); // i = 5 scored 40: filled red
    expect(
      find.bySemanticsLabel(
        'Répétitions de la série : 13 comptées, 1 refusées',
      ),
      findsOneWidget,
    );
  });

  testWidgets('pause: images shown, nothing counted, then resume', (
    tester,
  ) async {
    final source = _Manual();
    final voice = _Voice();
    await tester.pumpWidget(
      MaterialApp(
        theme: Studio.theme(),
        home: SessionScreen(
          thresholds: thresholds,
          exercise: 'squat',
          view: 'profil',
          source: source,
          voice: voice,
          plan: const WorkoutPlan(targetReps: 5, sets: 1, restS: 0),
        ),
      ),
    );
    await tester.tap(find.text('Pause'));
    await tester.pump();
    expect(find.text('En pause'), findsOneWidget);
    expect(voice.said.last, 'Pause.');
    // The whole squat recording during the pause: no repetition counted.
    for (final row in frames) {
      source.controller.add(sample(row));
      await tester.pump(const Duration(milliseconds: 5));
    }
    expect(find.text('0 / 5'), findsOneWidget);
    await tester.tap(find.text('Reprendre'));
    await tester.pump();
    expect(find.text('En pause'), findsNothing);
    expect(voice.said.last, 'On reprend.');
    // The same movement again after the pause is counted (shifted in time).
    final shift = frames.last.$1 + 1000000;
    for (final row in frames) {
      source.controller.add(sample((row.$1 + shift, row.$2)));
      await tester.pump(const Duration(milliseconds: 5));
    }
    expect(find.text('2 / 5'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  group('live symmetry (face view)', () {
    test(
      'band follows the bilan symmetry sub-score; side is the more bent knee',
      () {
        // symmetry_scale_deg 20, good_part 80, weak_part 60: good ≤ 4°, warn ≤ 8°.
        expect(symmetryReading(100, 103, thresholds)!.$3, SymmetryBand.good);
        expect(symmetryReading(100, 106, thresholds)!.$3, SymmetryBand.warn);
        expect(symmetryReading(100, 112, thresholds)!.$3, SymmetryBand.bad);
        expect(symmetryReading(95, 110, thresholds)!.$2, 'gauche');
        expect(symmetryReading(110, 95, thresholds)!.$2, 'droite');
        expect(symmetryReading(100, 100.4, thresholds)!.$2, isNull);
        expect(symmetryReading(null, 100, thresholds), isNull);
      },
    );

    testWidgets('bar says which knee bends more', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SymmetryBar(left: 92, right: 99, thresholds: thresholds),
          ),
        ),
      );
      expect(find.text('7°'), findsOneWidget);
      expect(find.text('genou gauche plus fléchi de 7°'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Symétrie : genou gauche plus fléchi de 7°'),
        findsOneWidget,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SymmetryBar(left: null, right: 99, thresholds: thresholds),
          ),
        ),
      );
      expect(find.textContaining('SYMÉTRIE'), findsNothing);
    });
  });

  Future<_Voice> playSession(
    WidgetTester tester, {
    required AppSettings settings,
    bool tempo = false,
    void Function()? afterSetup,
  }) async {
    final source = _Manual();
    final voice = _Voice();
    await tester.pumpWidget(
      MaterialApp(
        theme: Studio.theme(),
        home: SessionScreen(
          thresholds: thresholds,
          exercise: 'squat',
          view: 'profil',
          source: source,
          voice: voice,
          settings: settings,
          plan: const WorkoutPlan(targetReps: 10, sets: 1, restS: 0),
        ),
      ),
    );
    if (tempo) {
      await tester.tap(find.text('Tempo'));
      await tester.pump();
    }
    afterSetup?.call();
    for (final row in frames) {
      source.controller.add(sample(row));
      await tester.pump(const Duration(milliseconds: 5));
    }
    // Let the cue queue speak.
    for (var i = 0; i < 20; i++) {
      source.controller.add(sample((frames.last.$1 + 200000 * (i + 1), null)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    return voice;
  }

  testWidgets(
    'Coach Pro speaks the measured tempo and score of a counted rep',
    (tester) async {
      final pro = await playSession(
        tester,
        settings: const AppSettings(verbosity: Verbosity.pro),
      );
      final cue = pro.said.where((s) => s.startsWith('Tempo ')).toList();
      expect(cue, isNotEmpty, reason: pro.said.join(' | '));
      expect(
        cue.first,
        matches(RegExp(r'^Tempo [0-9.]+, [0-9.]+, [0-9.]+\. Score \d+\.$')),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
      final standard = await playSession(tester, settings: const AppSettings());
      expect(standard.said.where((s) => s.startsWith('Tempo ')), isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets('tempo guide: a light haptic tap at each phase change', (
    tester,
  ) async {
    final taps = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') taps.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    int clicks() =>
        taps.where((a) => a == 'HapticFeedbackType.selectionClick').length;
    // Baseline: the same recording without the guide (the placement countdown
    // clicks too).
    await playSession(tester, settings: const AppSettings());
    final baseline = clicks();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    // With the guide; taps from the toggle itself are dropped.
    await playSession(
      tester,
      settings: const AppSettings(),
      tempo: true,
      afterSetup: taps.clear,
    );
    expect(clicks(), greaterThan(baseline));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  Future<_Voice> playWithHistory(
    WidgetTester tester,
    List<HistoryEntry> past,
  ) async {
    final source = _Manual();
    final voice = _Voice();
    await tester.pumpWidget(
      MaterialApp(
        theme: Studio.theme(),
        home: SessionScreen(
          thresholds: thresholds,
          exercise: 'squat',
          view: 'profil',
          source: source,
          voice: voice,
          history: _History(past),
        ),
      ),
    );
    await tester.pump();
    for (final row in frames) {
      source.controller.add(sample(row));
      await tester.pump(const Duration(milliseconds: 5));
    }
    return voice;
  }

  HistoryEntry past(String exercise, int counted) => HistoryEntry(
    date: DateTime(2026, 12, 20),
    exercise: exercise,
    view: 'profil',
    counted: counted,
    attempts: counted,
    seconds: 60,
  );

  testWidgets(
    'live record: announced once when the best saved count is passed',
    (tester) async {
      // Best saved squat session: 1 repetition (a dips session of 9 does not count).
      final voice = await playWithHistory(tester, [
        past('squat', 1),
        past('dips', 9),
      ]);
      expect(voice.said.where((s) => s.startsWith('Nouveau record')).toList(), [
        'Nouveau record : 2 répétitions !',
      ]);
      expect(find.text('Record battu'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets('no live record when not beaten, nor on a first session', (
    tester,
  ) async {
    for (final history in [
      [past('squat', 5)],
      <HistoryEntry>[],
    ]) {
      final voice = await playWithHistory(tester, history);
      expect(voice.said.where((s) => s.startsWith('Nouveau record')), isEmpty);
      expect(find.text('Record battu'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    }
  });

  testWidgets(
    'finishing says a short summary and lets it play over the bilan',
    (tester) async {
      final source = _Manual();
      final voice = _Voice();
      await tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: SessionScreen(
            thresholds: thresholds,
            exercise: 'squat',
            view: 'profil',
            source: source,
            voice: voice,
          ),
        ),
      );
      for (final row in frames) {
        source.controller.add(sample(row));
        await tester.pump(const Duration(milliseconds: 5));
      }
      final stopsBefore = voice.stops;
      await tester.tap(find.text('Terminer'));
      await tester.pumpAndSettle();
      expect(voice.said.last, startsWith('Séance terminée : 2 répétitions.'));
      // The session screen is gone (bilan shown) without cutting that sentence.
      expect(find.text('Bilan'), findsOneWidget);
      expect(voice.stops, stopsBefore);
    },
  );

  test('session clock: m:ss from image time', () {
    expect(sessionClock(0), '0:00');
    expect(sessionClock(65400000), '1:05');
    expect(sessionClock(-5), '0:00');
  });

  testWidgets('the HUD clock follows the images, not the wall clock', (
    tester,
  ) async {
    final source = _Manual();
    await tester.pumpWidget(
      MaterialApp(
        theme: Studio.theme(),
        home: SessionScreen(
          thresholds: thresholds,
          exercise: 'squat',
          view: 'profil',
          source: source,
        ),
      ),
    );
    for (final row in frames) {
      source.controller.add(sample(row));
      await tester.pump(const Duration(milliseconds: 5));
    }
    final span = frames.last.$1 - frames.first.$1;
    expect(find.text(sessionClock(span)), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('"Vibrations" off: a whole session without a single vibration', (
    tester,
  ) async {
    final taps = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') taps.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await playSession(tester, settings: const AppSettings(), tempo: true);
    expect(taps, isNotEmpty); // on by default
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    taps.clear();
    await playSession(
      tester,
      settings: const AppSettings(haptics: false),
      tempo: true,
    );
    expect(taps, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'rest screen with "+15 s" at 375x667, text x$scale: fits, accessible',
      (tester) async {
        tester.view.physicalSize = const Size(375, 667);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final handle = tester.ensureSemantics();
        var extended = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: Studio.theme(),
            home: Scaffold(
              body: RestOverlay(
                remainingS: 41.2,
                totalS: 60,
                finishedSet: 1,
                finishedCount: 8,
                nextSet: 2,
                sets: 3,
                target: 8,
                onSkip: () {},
                extendS: 15,
                onExtend: () => extended++,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        // At x2 the rest screen scrolls: reach the button as the user would.
        await tester.ensureVisible(find.text('+15 s'));
        await tester.pump();
        await tester.tap(find.text('+15 s'));
        expect(extended, 1);
        if (scale == 1.0) {
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        }
        handle.dispose();
      },
    );
  }
}

class _History implements HistoryStore {
  _History(this.entries);
  final List<HistoryEntry> entries;
  @override
  Future<List<HistoryEntry>> load() async => List.of(entries);
  @override
  Future<void> add(HistoryEntry entry) async {}
}
