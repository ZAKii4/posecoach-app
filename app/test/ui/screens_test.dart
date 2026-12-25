import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/camera/pose_camera.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/frame_source.dart';
import 'package:posecoach/session/history.dart';
import 'package:posecoach/coaching/demo.dart';
import 'package:posecoach/platform/phone.dart';
import 'package:posecoach/session/emergency_contact.dart';
import 'package:posecoach/recognition/exercise_classifier.dart';
import 'package:posecoach/ui/augmented_painter.dart';
import 'package:posecoach/ui/history_screen.dart';
import 'package:posecoach/ui/overlay.dart';
import 'package:posecoach/ui/performance_test_screen.dart';
import 'package:posecoach/session/session_controller.dart';
import 'package:posecoach/ui/home_screen.dart';
import 'package:posecoach/ui/session_screen.dart';
import 'package:posecoach/ui/summary_screen.dart';
import 'package:posecoach/ui/surveillance_screen.dart';

/// The replay timers live in the test's simulated clock: advance it, frame after frame.
Future<void> pumpReplay(WidgetTester tester) async {
  for (var i = 0; i < 400; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// Emits one sample with the given image quality and no person.
class _QualitySource implements FrameSource {
  _QualitySource(this.quality);

  final FrameQuality quality;
  final _controller = StreamController<PoseSample>();

  @override
  Stream<PoseSample> get samples => _controller.stream;

  @override
  Future<void> start() async => _controller.add(
    PoseSample(
      t: 0,
      frame: null,
      inferenceMicros: 0,
      width: 480,
      height: 640,
      quality: quality,
    ),
  );

  @override
  Future<void> stop() async => _controller.close();

  @override
  Widget preview(Widget skeleton) => skeleton;
}

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );

  List<PoseFrame> framesOf(String scenario) => [
    for (final row
        in ((fixture['scenarios'] as Map)[scenario] as Map)['frames'] as List)
      if ((row[1] as List).isNotEmpty)
        PoseFrame(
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
  ];

  testWidgets('the bilan shows the velocity loss and the fatigue alerts', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SummaryScreen(
          summary: SessionSummary(
            exercise: 'squat',
            counted: 8,
            attempts: 8,
            errorCounts: {},
            seconds: 40,
            maxLossPct: 34.4,
            fatigueAlerts: 2,
          ),
        ),
      ),
    );
    expect(
      find.textContaining('Perte de vitesse maximale : 34 %'),
      findsOneWidget,
    );
    expect(find.textContaining('fatigue signalée 2×'), findsOneWidget);
  });

  testWidgets('leaving the app ends the session on the bilan (M22)', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SessionScreen(
          thresholds: thresholds,
          exercise: 'squat',
          view: 'profil',
          source: ReplaySource(framesOf('squat'), speed: 1),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    // Frames are off while paused: the bilan is there when the user comes back.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Bilan'), findsOneWidget);
    await tester.pump(const Duration(minutes: 2)); // let the replay timers end
  });

  testWidgets('a dark image says so on the session screen (V5)', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SessionScreen(
          thresholds: thresholds,
          exercise: 'squat',
          view: 'profil',
          source: _QualitySource(const FrameQuality(10, 500, false)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Trop sombre'), findsOneWidget);
  });

  testWidgets('a replayed squat session ends on the bilan', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SessionScreen(
          thresholds: thresholds,
          exercise: 'squat',
          view: 'profil',
          source: ReplaySource(framesOf('squat'), speed: 1e6),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bilan'), findsOneWidget);
    expect(find.textContaining('répétitions'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Retour à l’accueil'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Retour à l’accueil'), findsOneWidget);
  });

  testWidgets(
    'a fall alert takes over the screen and "Je vais bien" dismisses it',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SurveillanceScreen(
            thresholds: thresholds,
            source: ReplaySource(framesOf('fall_still'), speed: 1e6),
          ),
        ),
      );
      await pumpReplay(tester);
      expect(find.text('Chute détectée'), findsOneWidget);
      await tester.tap(find.text('Je vais bien'));
      await tester.pump();
      expect(find.text('Chute détectée'), findsNothing);
      expect(find.text('Surveillance active'), findsOneWidget);
      // B3: the log keeps the alert and the answer.
      await tester.tap(find.textContaining('Journal'));
      await tester.pumpAndSettle();
      expect(find.text('Alerte chute'), findsOneWidget);
      expect(find.text('Je vais bien'), findsOneWidget);
    },
  );

  testWidgets('the alert can be tested without calling anyone (B3)', (
    tester,
  ) async {
    final dialer = _CountingDialer();
    await tester.pumpWidget(
      MaterialApp(
        home: SurveillanceScreen(
          thresholds: thresholds,
          source: _QualitySource(const FrameQuality(120, 200, true)),
          contacts: _FixedContact('0612345678'),
          dialer: dialer,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Tester l’alerte'));
    await tester.pump();
    expect(find.text('Test de l’alerte'), findsOneWidget);
    expect(find.text('Test : personne ne sera appelé.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 31));
    expect(dialer.calls, 0);
    await tester.tap(find.text('Je vais bien'));
    await tester.pump();
    expect(find.text('Tester l’alerte'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the home screen offers the three exercises and the modes', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(thresholds: thresholds)),
    );
    for (final text in [
      'Squat',
      'Dips',
      'Jump squat',
      'De profil',
      'De face',
    ]) {
      await tester.scrollUntilVisible(find.text(text), 100);
      expect(find.text(text), findsOneWidget);
    }
    // Lot 1: target from thresholds.json (8), sets, rest and strict mode.
    for (final text in const ['Répétitions par série', '8', 'Mode strict']) {
      await tester.scrollUntilVisible(find.text(text), 100);
      expect(find.text(text), findsOneWidget);
    }
    // The list scrolls: the lower buttons are built once on screen.
    for (final text in const [
      'Commencer la séance',
      'Voir la démonstration',
      'Surveillance (chutes)',
    ]) {
      await tester.scrollUntilVisible(find.text(text), 100);
      expect(find.text(text), findsOneWidget);
    }
  });

  testWidgets(
    'a set target shows "n / target" and the sets on the bilan (F4)',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SessionScreen(
            thresholds: thresholds,
            exercise: 'squat',
            view: 'profil',
            source: ReplaySource(framesOf('squat'), speed: 1e6),
            plan: const WorkoutPlan(targetReps: 2),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('0 / 2'), findsOneWidget);
      expect(find.text('Série 1 / 1'), findsOneWidget);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pumpAndSettle(const Duration(seconds: 3));
      expect(find.text('Bilan'), findsOneWidget);
      expect(find.text('Séries : 2 (objectif 2)'), findsOneWidget);
    },
  );

  testWidgets(
    'the bilan replays the rep to work on, with the best as a ghost (F6)',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SessionScreen(
            thresholds: thresholds,
            exercise: 'squat',
            view: 'profil',
            source: ReplaySource(framesOf('squat'), speed: 1e6),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Revoir la meilleure (n°3)'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Revoir la meilleure (n°3)'), findsOneWidget);
      final worst = find.text(
        'Revoir celle à travailler (n°2), comparée à la meilleure',
      );
      await tester.scrollUntilVisible(
        worst,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(worst);
      await tester.pumpAndSettle();
      await tester.tap(worst);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Répétition à travailler'), findsOneWidget);
      // Below the angle curves now: scroll to it.
      await tester.scrollUntilVisible(
        find.textContaining('écart à la meilleure'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.textContaining('écart à la meilleure'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Descendez plus bas.'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      expect(
        find.textContaining('Tentative n°2 · non comptée'),
        findsOneWidget,
      );
      expect(find.text('Descendez plus bas.'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('En bleu'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.textContaining('En bleu'), findsOneWidget);
      await tester.ensureVisible(find.text('Ralenti ×0,5'));
      await tester.tap(find.text('Ralenti ×0,5'));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a slow phone says the posture advice is off (F8)', (
    tester,
  ) async {
    final all = framesOf('squat');
    await tester.pumpWidget(
      MaterialApp(
        home: SessionScreen(
          thresholds: thresholds,
          exercise: 'squat',
          view: 'profil',
          // One image in three: about 3 images/s.
          source: ReplaySource([
            for (var i = 0; i < all.length; i += 3) all[i],
          ]),
        ),
      ),
    );
    var seen = false;
    for (var i = 0; i < 700 && !seen; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      seen = find.textContaining('iPhone trop lent').evaluate().isNotEmpty;
    }
    expect(seen, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  });

  testWidgets('a finished session is saved and shows up in the history (F1)', (
    tester,
  ) async {
    final store = _MemoryHistory();
    await tester.pumpWidget(
      MaterialApp(
        home: SessionScreen(
          thresholds: thresholds,
          exercise: 'squat',
          view: 'profil',
          source: ReplaySource(framesOf('squat'), speed: 1e6),
          history: store,
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pumpAndSettle();
    expect(store.entries.single.counted, 2);
    expect(store.entries.single.view, 'profil');

    // A new app (new key): the old navigator still holds the bilan route.
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        home: HistoryScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('record : 2 répétitions'), findsOneWidget);
    expect(find.textContaining('2 répétitions'), findsWidgets);
    await tester.tap(find.text('Dips'));
    await tester.pumpAndSettle();
    expect(
      find.text('Aucune séance enregistrée pour cet exercice.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'a session started from the home screen lands in the history (F1)',
    (tester) async {
      final store = _MemoryHistory();
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            thresholds: thresholds,
            history: store,
            camera: () => ReplaySource(framesOf('squat'), speed: 1e6),
          ),
        ),
      );
      await tester.tap(find.text('Commencer la séance'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Bilan'), findsOneWidget);
      expect(store.entries.single.counted, 2);
    },
  );

  testWidgets('the demonstration plays and states the targets (F7)', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(thresholds: thresholds)),
    );
    final demo = find.text('Voir la démonstration');
    await tester.scrollUntilVisible(demo, 100);
    await tester.tap(demo);
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 2),
    );
    expect(find.text('Démonstration : Squat'), findsOneWidget);
    expect(
      find.textContaining('Descendez jusqu’à 100° au genou'),
      findsOneWidget,
    );
    final before =
        find.textContaining('Genou : ').evaluate().single.widget as Text;
    await tester.pump(const Duration(milliseconds: 1600));
    final after =
        find.textContaining('Genou : ').evaluate().single.widget as Text;
    expect(after.data, isNot(before.data)); // the knee angle changes: it moves
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('chair stand test: countdown, stands, then the CDC table (F9)', (
    tester,
  ) async {
    // The squat demonstration goes from 175 to 85 degrees: each squat is a stand.
    await tester.pumpWidget(
      MaterialApp(
        home: PerformanceTestScreen(
          test: PerformanceTest.chairStand,
          thresholds: thresholds,
          source: ReplaySource(
            demoFrames('squat', thresholds, reps: 6),
            speed: 1e6,
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('levers en'), findsOneWidget);
    expect(find.textContaining('Repères CDC'), findsOneWidget);
    // The demonstration raises its arms forward: the protocol voids the test.
    expect(find.textContaining('Les bras ont servi'), findsOneWidget);
    expect(find.text('Fermer'), findsOneWidget);
  });

  testWidgets(
    'mobility test: three deep squats, then the deepest values (F9)',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PerformanceTestScreen(
            test: PerformanceTest.mobility,
            thresholds: thresholds,
            source: ReplaySource(
              demoFrames('squat', thresholds, reps: 6),
              speed: 1e6,
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Squat le plus profond'), findsOneWidget);
      expect(
        find.text('Genou : 85° (plus petit = plus profond)'),
        findsOneWidget,
      );
      expect(find.textContaining('Tibia : '), findsOneWidget);
    },
  );

  testWidgets(
    'the home screen suggests the next target from the history (F10)',
    (tester) async {
      final store = _MemoryHistory()
        ..entries.add(
          HistoryEntry(
            date: DateTime(2026, 12, 22),
            exercise: 'squat',
            view: 'profil',
            counted: 24,
            attempts: 24,
            seconds: 120,
            targetReps: 8,
            setCounts: const [8, 8, 8],
            maxLossPct: 12,
          ),
        );
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(thresholds: thresholds, history: store),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Suggestion : 10 par série'), findsOneWidget);
      await tester.tap(find.text('Utiliser'));
      await tester.pump();
      await tester.scrollUntilVisible(find.text('10'), 100);
      expect(find.text('10'), findsOneWidget); // the dropdown now shows 10
      await tester.scrollUntilVisible(find.text('Dips'), -100);
      await tester.ensureVisible(find.text('Dips'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dips'));
      await tester.pump();
      expect(
        find.textContaining('Suggestion'),
        findsNothing,
      ); // no dips history
    },
  );

  testWidgets(
    'after a fall, the contact call opens when nobody answers (F11)',
    (tester) async {
      final dialer = RecordingDialer();
      await tester.pumpWidget(
        MaterialApp(
          home: SurveillanceScreen(
            thresholds: thresholds,
            source: ReplaySource(framesOf('fall_still'), speed: 1e6),
            contacts: MemoryContactStore('0612345678'),
            dialer: dialer,
          ),
        ),
      );
      await pumpReplay(tester);
      expect(find.text('Chute détectée'), findsOneWidget);
      // The replay may already have run a few seconds of the countdown.
      expect(
        find.textContaining('Appel de votre contact dans'),
        findsOneWidget,
      );
      expect(dialer.calls, isEmpty);
      await tester.pump(const Duration(seconds: 31));
      expect(dialer.calls, ['0612345678']);
      expect(find.text('Appel proposé au 0612345678.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('"Je vais bien" cancels the call (F11)', (tester) async {
    final dialer = RecordingDialer();
    await tester.pumpWidget(
      MaterialApp(
        home: SurveillanceScreen(
          thresholds: thresholds,
          source: ReplaySource(framesOf('fall_still'), speed: 1e6),
          contacts: MemoryContactStore('0612345678'),
          dialer: dialer,
        ),
      ),
    );
    await pumpReplay(tester);
    await tester.tap(find.text('Je vais bien'));
    await tester.pump(const Duration(seconds: 40));
    expect(dialer.calls, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a wrong number is refused and nothing is saved (F11)', (
    tester,
  ) async {
    final contacts = MemoryContactStore();
    await tester.pumpWidget(
      MaterialApp(
        home: SurveillanceScreen(
          thresholds: thresholds,
          source: ReplaySource(const []),
          contacts: contacts,
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), '12ab');
    await tester.tap(find.text('Enregistrer'));
    await tester.pump();
    expect(find.textContaining('Numéro non reconnu'), findsOneWidget);
    expect(contacts.number, isNull);
    await tester.enterText(find.byType(TextField), '06 12 34 56 78');
    await tester.tap(find.text('Enregistrer'));
    await tester.pump();
    expect(contacts.number, '0612345678');
  });

  testWidgets('the ghost can be hidden from the session screen (B1)', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SessionScreen(
          thresholds: thresholds,
          exercise: 'squat',
          view: 'profil',
          source: _QualitySource(const FrameQuality(120, 200, true)),
        ),
      ),
    );
    await tester.pump();
    FilterChip chip() =>
        tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Fantôme'));
    expect(chip().selected, isTrue);
    await tester.tap(find.text('Fantôme'));
    await tester.pump();
    expect(chip().selected, isFalse);
  });

  testWidgets('the augmented layer paints every image of a squat (B1)', (
    tester,
  ) async {
    final controller = SessionController(
      thresholds,
      exercise: 'squat',
      view: 'profil',
    );
    final guide = PlacementGuide(thresholds);
    for (final frame in framesOf('squat')) {
      final update = controller.process(frame, frame.t);
      guide.update(frame, frame.t);
      await tester.pumpWidget(
        SizedBox(
          width: 480,
          height: 640,
          child: CustomPaint(
            painter: AugmentedPainter(
              thresholds: thresholds,
              exercise: 'squat',
              update: update,
              placement: guide.phase,
              countdown: guide.remaining,
            ),
          ),
        ),
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'auto mode recognises the squats and counts from the start (B3)',
    (tester) async {
      final rec = jsonDecode(
        File('test/fixtures/recognition.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final model = ExerciseModel.parse(jsonEncode(rec['model']));
      final c = (rec['cases'] as List).first as Map;
      final frames = [
        for (final row in c['frames'] as List)
          PoseFrame(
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
            c['width'] as int,
            c['height'] as int,
          ),
      ];
      final store = _MemoryHistory();
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            thresholds: thresholds,
            history: store,
            model: model,
            camera: () => ReplaySource(frames, speed: 1e6),
          ),
        ),
      );
      await tester.tap(find.text('Auto'));
      await tester.pump();
      expect(find.textContaining('Détection auto'), findsOneWidget);
      await tester.tap(find.text('Commencer la séance'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Bilan'), findsOneWidget);
      final entry = store.entries.single;
      expect(entry.exercise, 'squat');
      expect(entry.counted, greaterThanOrEqualTo(1));
    },
  );
}

class _MemoryHistory implements HistoryStore {
  final entries = <HistoryEntry>[];

  @override
  Future<List<HistoryEntry>> load() async => List.of(entries);

  @override
  Future<void> add(HistoryEntry entry) async => entries.add(entry);
}

class _CountingDialer implements Dialer {
  int calls = 0;

  @override
  Future<bool> call(String number) async {
    calls++;
    return true;
  }
}

class _FixedContact implements ContactStore {
  _FixedContact(this.number);

  final String number;

  @override
  Future<String?> load() async => number;

  @override
  Future<void> save(String? number) async {}
}
