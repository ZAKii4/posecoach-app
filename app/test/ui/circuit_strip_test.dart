// Circuit strip: one segment per exercise block, as wide as its repetitions.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/session/circuit.dart';
import 'package:posecoach/ui/circuit_screen.dart';
import 'package:posecoach/ui/theme.dart';

void main() {
  testWidgets('segment widths follow the repetitions; rests are gaps', (
    tester,
  ) async {
    const circuit = Circuit('t', 'Test', 'profil', [
      CircuitStep.exercise('squat', 12),
      CircuitStep.rest(30),
      CircuitStep.exercise('dips', 6),
    ]);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 304, child: CircuitStrip(circuit: circuit)),
        ),
      ),
    );
    final boxes = find.byType(DecoratedBox);
    expect(boxes, findsNWidgets(2));
    final squat = tester.getSize(boxes.at(0));
    final dips = tester.getSize(boxes.at(1));
    // 304 - 4 (rest gap) = 300 split 12:6.
    expect(squat.width, closeTo(200, 0.01));
    expect(dips.width, closeTo(100, 0.01));
    expect(squat.height, 10);
    final colours = [
      for (final e in tester.widgetList<DecoratedBox>(boxes))
        (e.decoration as BoxDecoration).color,
    ];
    expect(colours, [Studio.accent, Studio.info]);
    expect(
      find.bySemanticsLabel('Squat ×12, repos 30 s, Dips ×6'),
      findsOneWidget,
    );
  });

  testWidgets('during a run: later blocks faded, the current one outlined', (
    tester,
  ) async {
    const circuit = Circuit('t', 'Test', 'profil', [
      CircuitStep.exercise('squat', 10),
      CircuitStep.rest(30),
      CircuitStep.exercise('dips', 10),
    ]);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: CircuitStrip(circuit: circuit, current: 0),
          ),
        ),
      ),
    );
    final decorations = [
      for (final e in tester.widgetList<DecoratedBox>(
        find.byType(DecoratedBox),
      ))
        e.decoration as BoxDecoration,
    ];
    expect(decorations[0].border, isNotNull); // current
    expect(decorations[0].color!.a, 1);
    expect(decorations[1].border, isNull);
    expect(decorations[1].color!.a, closeTo(0.3, 0.01)); // still to come
  });
}
