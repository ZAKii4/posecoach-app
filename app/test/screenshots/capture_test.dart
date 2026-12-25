// Real-font screenshots of the Studio screens for the report and the defence.
// Off by default; run:  CAPTURE_DIR=../docs/figures/app flutter test test/screenshots
// Data: the synthetic squat of the parity fixture and invented-free history entries
// built here (no personal data).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart' show CameraException;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/camera/pose_camera.dart';
import 'package:posecoach/coaching/demo.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/custom_circuit.dart';
import 'package:posecoach/session/emergency_contact.dart';
import 'package:posecoach/session/frame_source.dart';
import 'package:posecoach/session/history.dart';
import 'package:posecoach/session/session_controller.dart';
import 'package:posecoach/session/settings.dart';
import 'package:posecoach/ui/bilan_card.dart';
import 'package:posecoach/ui/circuit_screen.dart';
import 'package:posecoach/ui/custom_circuit_screen.dart';
import 'package:posecoach/ui/demo_screen.dart';
import 'package:posecoach/ui/fall_lab_screen.dart';
import 'package:posecoach/ui/history_screen.dart';
import 'package:posecoach/ui/home_screen.dart';
import 'package:posecoach/ui/onboarding_screen.dart';
import 'package:posecoach/ui/review_screen.dart';
import 'package:posecoach/ui/session_screen.dart';
import 'package:posecoach/ui/summary_screen.dart';
import 'package:posecoach/ui/surveillance_screen.dart';
import 'package:posecoach/ui/test_progress_screen.dart';
import 'package:posecoach/ui/theme.dart';

import '../ui/review_analysis_test.dart' show twoReps;
import '../ui/test_progress_test.dart' show MemoryTests, sampleTests;

import '../session/session_controller_test.dart' show frameOf;

final _dir = Platform.environment['CAPTURE_DIR'];
const _boundary = Key('capture');
const _phone = Size(390, 844);

Future<void> _fonts() async {
  final cache =
      '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/homebrew/share/flutter'}'
      '/bin/cache/artifacts/material_fonts';
  // Roboto stands in for the iOS system font (Studio.font) on the Mac.
  for (final family in ['Roboto', Studio.font]) {
    final loader = FontLoader(family);
    for (final w in ['Regular', 'Medium', 'Bold', 'Black']) {
      final bytes = File('$cache/Roboto-$w.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      Future.value(
        ByteData.view(
          File('$cache/MaterialIcons-Regular.otf').readAsBytesSync().buffer,
        ),
      ),
    );
  await icons.load();
}

Widget _app(Widget home) => RepaintBoundary(
  key: _boundary,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: Studio.theme(),
    home: home,
  ),
);

Future<void> _shot(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundary),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$_dir/$name.png').writeAsBytes(png!.buffer.asUint8List());
  });
}

class _Store implements HistoryStore {
  _Store(this.entries);
  final List<HistoryEntry> entries;
  @override
  Future<List<HistoryEntry>> load() async => List.of(entries);
  @override
  Future<void> add(HistoryEntry entry) async => entries.add(entry);
}

class _Manual implements FrameSource {
  final controller = StreamController<PoseSample>();
  @override
  Stream<PoseSample> get samples => controller.stream;
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async {}
  @override
  // As the camera plugin lays it out: the picture has the proportions of the image.
  Widget preview(Widget skeleton) => AspectRatio(
    aspectRatio: 480 / 640,
    child: ColoredBox(color: const Color(0xFF1A1F26), child: skeleton),
  );
}

/// A real camera seen by the screens: flip button, mirrored drawing, refusal.
class _Camera extends _Manual implements LiveCamera {
  _Camera({this.mirrored = false, this.refused = false});
  final bool refused;
  @override
  final bool mirrored;
  @override
  Future<void> start() async {
    if (refused) throw CameraException('CameraAccessDenied', '');
  }

  @override
  Future<void> switchLens() async {}
  @override
  Future<void> restart() async {}
  @override
  Future<void> setLandscape(bool landscape) async {}
}

/// Landscape images: 640×480.
class _ManualWide extends _Manual {
  @override
  Widget preview(Widget skeleton) => AspectRatio(
    aspectRatio: 640 / 480,
    child: ColoredBox(color: const Color(0xFF1A1F26), child: skeleton),
  );
}

/// The same person at the same height in a 640×480 image: pixels keep their proportions.
PoseFrame _wide(PoseFrame f) => PoseFrame(
  f.t,
  [
    for (final p in f.landmarks)
      Landmark(0.5 + (p.x - 0.5) * (480 / 640) * (480 / 640), p.y, p.z, p.v),
  ],
  640,
  480,
);

PoseSample _sample(PoseFrame f) => PoseSample(
  t: f.t,
  frame: f,
  inferenceMicros: 0,
  width: f.width,
  height: f.height,
);

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );
  final rows =
      ((fixture['scenarios'] as Map)['squat'] as Map)['frames'] as List;
  final now = DateTime.now();
  // One hour before now: no synthetic session lies in the future.
  DateTime ago(int days) => now.subtract(Duration(days: days, hours: 1));
  HistoryEntry entry(
    int days,
    String exercise,
    int counted,
    double score, {
    double? jump,
    double range = 112,
    double regularity = 86,
  }) => HistoryEntry(
    date: ago(days),
    exercise: exercise,
    view: 'profil',
    counted: counted,
    attempts: counted + 1,
    seconds: 75,
    meanScore: score,
    meanRangeDeg: range,
    meanRegularity: regularity,
    bestJumpM: jump,
    maxLossPct: 11,
  );
  final history = [
    entry(9, 'squat', 8, 71),
    entry(6, 'squat', 10, 76),
    entry(4, 'jump_squat', 6, 74, jump: 0.27),
    entry(2, 'squat', 12, 82, regularity: 91),
    entry(1, 'jump_squat', 8, 79, jump: 0.31),
    entry(0, 'squat', 14, 88, range: 118),
  ];

  SessionController played() {
    final c = SessionController(thresholds, exercise: 'squat', view: 'profil');
    for (final row in rows) {
      final t = row[0] as int;
      c.process(frameOf(row[1] as List, t, fixture), t);
    }
    return c;
  }

  setUpAll(() async {
    final dir = _dir;
    if (dir != null) {
      Directory(dir).createSync(recursive: true);
      await _fonts();
    }
  });

  void capture(String name, Future<void> Function(WidgetTester t) body) =>
      testWidgets(name, (tester) async {
        tester.view.physicalSize = _phone;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await body(tester);
      }, skip: _dir == null);

  capture('home', (tester) async {
    await tester.pumpWidget(
      _app(
        HomeScreen(
          thresholds: thresholds,
          history: _Store(List.of(history)),
          settings: MemorySettingsStore(
            const AppSettings(onboarded: true, weeklyReps: 100),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _shot(tester, 'app_home');
  });

  capture('session HUD', (tester) async {
    final source = _Manual();
    await tester.pumpWidget(
      _app(
        SessionScreen(
          thresholds: thresholds,
          exercise: 'squat',
          view: 'profil',
          source: source,
          plan: const WorkoutPlan(targetReps: 5, sets: 3, restS: 60),
        ),
      ),
    );
    // The synthetic demo squat (coaching/demo.dart), stopped near the bottom of rep 2.
    final demo = demoFrames('squat', thresholds);
    for (final f in demo.take(demo.length * 5 ~/ 9)) {
      source.controller.add(
        PoseSample(
          t: f.t,
          frame: f,
          inferenceMicros: 0,
          width: 480,
          height: 640,
        ),
      );
      await tester.pump(const Duration(milliseconds: 5));
    }
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, 'app_session_hud');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  capture('placement advice', (tester) async {
    final source = _Manual();
    await tester.pumpWidget(
      _app(
        SessionScreen(
          thresholds: thresholds,
          exercise: 'squat',
          view: 'profil',
          source: source,
        ),
      ),
    );
    final f = demoFrames('squat', thresholds).first;
    // The same person, too close: the feet are below the image.
    final close = PoseFrame(
      0,
      [
        for (final p in f.landmarks)
          Landmark(0.5 + (p.x - 0.5) * 1.35, 0.1 + p.y * 1.05, p.z, p.v),
      ],
      480,
      640,
    );
    source.controller.add(
      PoseSample(
        t: 0,
        frame: close,
        inferenceMicros: 0,
        width: 480,
        height: 640,
      ),
    );
    await tester.pump(const Duration(milliseconds: 5));
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, 'app_placement_advice');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  capture('front camera and refused camera', (tester) async {
    for (final (camera, name) in [
      (_Camera(mirrored: true), 'app_session_front'),
      (_Camera(refused: true), 'app_camera_denied'),
    ]) {
      await tester.pumpWidget(
        _app(
          SessionScreen(
            key: ValueKey(name),
            thresholds: thresholds,
            exercise: 'squat',
            view: 'profil',
            source: camera,
          ),
        ),
      );
      await tester.pump();
      if (!camera.refused) {
        // Placement: the countdown is running.
        for (final f in demoFrames('squat', thresholds).take(46)) {
          camera.controller.add(_sample(f));
          await tester.pump(const Duration(milliseconds: 5));
        }
      }
      await tester.pump(const Duration(milliseconds: 300));
      await _shot(tester, name);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    }
  });

  capture('test follow-up', (tester) async {
    await tester.pumpWidget(
      _app(
        TestProgressScreen(
          store: MemoryTests(sampleTests()),
          thresholds: thresholds,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _shot(tester, 'app_test_progress');
  });

  capture('fall explanation', (tester) async {
    await tester.pumpWidget(_app(FallLabScreen(thresholds: thresholds)));
    for (final (label, share, name) in [
      ('S’asseoir', 0.36, 'app_fall_sitting'),
      ('Chute sans se relever', 0.55, 'app_fall_confirming'),
    ]) {
      await tester.tap(find.text(label));
      await tester.pump();
      final slider = tester.widget<Slider>(find.byType(Slider));
      slider.onChanged!((slider.max * share).roundToDouble());
      await tester.pumpAndSettle();
      await _shot(tester, name);
    }
    await tester.pumpWidget(const SizedBox());
  });

  capture('landscape', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    final source = _ManualWide();
    await tester.pumpWidget(
      _app(
        SessionScreen(
          thresholds: thresholds,
          exercise: 'squat',
          view: 'profil',
          source: source,
          plan: const WorkoutPlan(targetReps: 5, sets: 3, restS: 30),
        ),
      ),
    );
    final frames = [for (final f in demoFrames('squat', thresholds)) _wide(f)];
    for (var t = 0; t < 6000000; t += 40000) {
      source.controller.add(
        _sample(PoseFrame(t, frames.first.landmarks, 640, 480)),
      );
      await tester.pump(const Duration(milliseconds: 1));
    }
    final turn = frames.length + frames.length ~/ 2;
    for (var i = 0; i < turn; i++) {
      source.controller.add(
        _sample(
          PoseFrame(
            6000000 + i * 40000,
            frames[i % frames.length].landmarks,
            640,
            480,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 5));
    }
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, 'app_session_landscape');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));

    await tester.pumpWidget(
      _app(
        SurveillanceScreen(
          thresholds: thresholds,
          source: _ManualWide(),
          contacts: MemoryContactStore(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, 'app_surveillance_landscape');
    await tester.tap(find.text('Tester l’alerte'));
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, 'app_alert_landscape');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));

    await tester.pumpWidget(
      _app(DemoScreen(exercise: 'squat', thresholds: thresholds)),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await _shot(tester, 'app_demo_landscape');
    await tester.pumpWidget(const SizedBox());
  });

  capture('bilan', (tester) async {
    final c = played();
    await tester.pumpWidget(
      _app(
        SummaryScreen(
          summary: c.summary(),
          review: c.review(),
          thresholds: thresholds,
          trace: c.trace,
          reps: c.reps,
          previous: [entry(3, 'squat', 1, 60)],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _shot(tester, 'app_bilan');
    await tester.scrollUntilVisible(
      find.byKey(const Key('rep_timeline')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await _shot(tester, 'app_bilan_timeline');
  });

  capture('review side by side', (tester) async {
    final review = played().review();
    await tester.pumpWidget(
      _app(
        ReviewScreen(
          clip: review.worst!,
          reference: review.best,
          title: 'Répétition à travailler',
          thresholds: thresholds,
          exercise: 'squat',
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Côte à côte'));
    await tester.pump();
    for (var i = 0; i < review.worst!.frames.length ~/ 2; i++) {
      await tester.tap(find.byTooltip('Image suivante'));
    }
    await tester.pump();
    await _shot(tester, 'app_review_side_by_side');
    await tester.pumpWidget(const SizedBox());

    // E4: two full demonstrations at 25 images/s, one leaning and slower.
    final (lean, clean) = twoReps();
    await tester.pumpWidget(
      _app(
        ReviewScreen(
          clip: lean,
          reference: clean,
          title: 'Répétition à travailler',
          thresholds: thresholds,
          exercise: 'squat',
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Écart max'));
    await tester.pump();
    await _shot(tester, 'app_review_moments');
    await tester.scrollUntilVisible(
      find.byKey(const Key('speed_curve')),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await _shot(tester, 'app_review_analysis');
    await tester.pumpWidget(const SizedBox());
  });

  capture('history', (tester) async {
    await tester.pumpWidget(
      _app(HistoryScreen(store: _Store(history), thresholds: thresholds)),
    );
    await tester.pumpAndSettle();
    await _shot(tester, 'app_history');
    await tester.scrollUntilVisible(
      find.byKey(const Key('trophy_gallery')),
      200,
    );
    await tester.pumpAndSettle();
    await _shot(tester, 'app_trophies');
  });

  capture('custom circuit', (tester) async {
    final store = _CircuitStore()
      ..saved = {
        'rest_s': 30,
        'blocks': [
          {'exercise': 'squat', 'reps': 12},
          {'exercise': 'dips', 'reps': 8},
          {'exercise': 'jump_squat', 'reps': 6},
        ],
      };
    await tester.pumpWidget(
      _app(
        CustomCircuitBuilder(
          thresholds: thresholds,
          store: store,
          onStart: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _shot(tester, 'app_custom_circuit');
  });

  capture('placement guide', (tester) async {
    await tester.pumpWidget(_app(OnboardingScreen(onDone: () {})));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Suivant'));
      await tester.pumpAndSettle();
    }
    await _shot(tester, 'app_placement_guide');
  });

  capture('bilan card', (tester) async {
    final c = played();
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Center(
            child: BilanCard(
              summary: c.summary(),
              reps: c.reps,
              date: DateTime(2026, 12, 24),
              records: const ['Meilleur score : 74/100 (avant 60/100)'],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _shot(tester, 'app_bilan_card');
  });

  capture('surveillance', (tester) async {
    final source = _Manual();
    await tester.pumpWidget(
      _app(SurveillanceScreen(thresholds: thresholds, source: source)),
    );
    final demo = demoFrames('squat', thresholds);
    for (final f in demo.take(10)) {
      source.controller.add(
        PoseSample(
          t: f.t,
          frame: f,
          inferenceMicros: 0,
          width: 480,
          height: 640,
        ),
      );
      await tester.pump(const Duration(milliseconds: 5));
    }
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, 'app_surveillance');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  capture('circuit picker', (tester) async {
    await tester.pumpWidget(
      _app(
        CircuitPickerScreen(
          thresholds: thresholds,
          open: (_) {},
          onCustom: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _shot(tester, 'app_circuits');
  });

  capture('demo', (tester) async {
    await tester.pumpWidget(
      _app(DemoScreen(exercise: 'squat', thresholds: thresholds)),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await _shot(tester, 'app_demo');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}

class _CircuitStore implements CircuitStore {
  Map<String, dynamic>? saved;
  @override
  Future<Map<String, dynamic>?> load() async => saved;
  @override
  Future<void> save(Map<String, dynamic> json) async => saved = json;
}
