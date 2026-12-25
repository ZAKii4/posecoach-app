// A circuit's exercise sessions follow the user's settings.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/camera/pose_camera.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/circuit.dart';
import 'package:posecoach/session/frame_source.dart';
import 'package:posecoach/session/settings.dart';
import 'package:posecoach/ui/circuit_screen.dart';
import 'package:posecoach/ui/session_screen.dart';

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

void main() {
  testWidgets('settings reach the session of each circuit step', (
    tester,
  ) async {
    final thresholds = Thresholds.parse(
      File('assets/thresholds.json').readAsStringSync(),
    );
    const settings = AppSettings(
      verbosity: Verbosity.minimal,
      hudLeft: false,
      haptics: false,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CircuitScreen(
          circuit: Circuit.all(thresholds).first,
          thresholds: thresholds,
          source: _Idle.new,
          settings: settings,
        ),
      ),
    );
    for (
      var i = 0;
      i < 100 && find.byType(SessionScreen).evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    final session = tester.widget<SessionScreen>(find.byType(SessionScreen));
    expect(session.settings, same(settings));
    expect(find.text('HUD droite'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
