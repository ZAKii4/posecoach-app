// R5: body heat map from measured errors only, and the 5-axis radar of the sub-scores.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/coaching/score.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/heat_map.dart';
import 'package:posecoach/session/session_controller.dart';
import 'package:posecoach/ui/charts.dart';
import 'package:posecoach/ui/summary_screen.dart';

void main() {
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );

  SessionSummary summary(
    String exercise,
    String view,
    Map<String, int> errors, {
    int attempts = 10,
    int unchecked = 0,
    RepScore? score,
  }) => SessionSummary(
    exercise: exercise,
    view: view,
    counted: attempts,
    attempts: attempts,
    errorCounts: errors,
    seconds: 60,
    uncheckedReps: unchecked,
    meanScore: score,
  );

  HeatZone zone(List<HeatZone> zones, String name) =>
      zones.firstWhere((z) => z.name == name);

  test('a squat in profile judges the trunk and the depth, not the elbows', () {
    final zones = heatZones(
      summary('squat', 'profil', {'trunk': 4, 'depth': 2}),
      thresholds,
    );
    expect(zone(zones, 'trunk').level, HeatLevel.bad); // 40 %
    expect(zone(zones, 'trunk').rate, closeTo(0.4, 1e-12));
    expect(zone(zones, 'knees').level, HeatLevel.warn); // 20 %
    expect(zone(zones, 'knees').codes, [
      'depth',
    ]); // knees_in needs the front view
    expect(zone(zones, 'elbows').level, HeatLevel.unmeasured);
    expect(zone(zones, 'feet').level, HeatLevel.unmeasured);
  });

  test(
    'from the front the knees also carry knees_in; the trunk is unmeasured',
    () {
      final zones = heatZones(
        summary('jump_squat', 'face', {'knees_in': 1, 'landing_stiff': 3}),
        thresholds,
      );
      expect(zone(zones, 'trunk').level, HeatLevel.unmeasured);
      expect(zone(zones, 'knees').codes, ['depth', 'knees_in']);
      expect(
        zone(zones, 'knees').level,
        HeatLevel.warn,
      ); // 10 %: not below warn_rate
      expect(zone(zones, 'feet').level, HeatLevel.bad);
    },
  );

  test('dips judge the elbows; nothing checked means nothing coloured', () {
    final dips = heatZones(summary('dips', 'profil', const {}), thresholds);
    expect(zone(dips, 'elbows').level, HeatLevel.good);
    expect(zone(dips, 'knees').level, HeatLevel.unmeasured);
    final slow = heatZones(
      summary('squat', 'profil', const {}, attempts: 4, unchecked: 4),
      thresholds,
    );
    expect(slow.every((z) => z.level == HeatLevel.unmeasured), isTrue);
  });

  test('radar vertices: axis 0 points up, an unmeasured axis has none', () {
    const c = Offset(100, 100);
    expect(radarVertex(0, 5, 100, c, 50), const Offset(100, 50));
    final half = radarVertex(0, 5, 50, c, 50);
    expect(half.dy, closeTo(75, 1e-9));
    final painter = RadarPainter(const {
      'amplitude': 100,
      'posture': 80,
      'control': null,
      'regularity': 60,
      'symmetry': 90,
    });
    expect(painter.vertices(const Size(200, 200)), hasLength(4));
  });

  testWidgets('the bilan shows the radar, the body map and the zone legend', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 4000);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: SummaryScreen(
          summary: summary('squat', 'profil', {
            'trunk': 4,
          }, score: const RepScore(100, 60, 45, 88, null, 75)),
          thresholds: thresholds,
        ),
      ),
    );
    expect(find.byKey(const Key('radar')), findsOneWidget);
    expect(find.byKey(const Key('heat_map')), findsOneWidget);
    expect(
      find.text('Dos et tronc : 40 % des tentatives (buste penché)'),
      findsOneWidget,
    );
    expect(find.text('Coudes : non mesuré dans cette vue'), findsOneWidget);
    expect(find.text('Genoux : 0 % des tentatives'), findsOneWidget);
  });
}
