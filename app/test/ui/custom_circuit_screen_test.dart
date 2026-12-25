// Custom circuit builder screen: add, reps, remove, rest, save, start; two phone sizes.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/circuit.dart';
import 'package:posecoach/session/custom_circuit.dart';
import 'package:posecoach/ui/circuit_screen.dart';
import 'package:posecoach/ui/custom_circuit_screen.dart';
import 'package:posecoach/ui/theme.dart';

final thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

class _Store implements CircuitStore {
  Map<String, dynamic>? saved;
  @override
  Future<Map<String, dynamic>?> load() async => saved;
  @override
  Future<void> save(Map<String, dynamic> json) async => saved = json;
}

void main() {
  for (final size in const [Size(375, 667), Size(430, 932)]) {
    testWidgets('build, save and start a circuit at ${size.width.round()} px', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = _Store();
      Circuit? started;
      await tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: CustomCircuitBuilder(
            thresholds: thresholds,
            store: store,
            onStart: (c) => started = c,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Ajoute un premier bloc'), findsOneWidget);
      await tester.tap(find.widgetWithText(ActionChip, 'Squat'));
      await tester.tap(find.widgetWithText(ActionChip, 'Dips'));
      await tester.tap(find.widgetWithText(ActionChip, 'Jump squat'));
      await tester.pumpAndSettle();
      expect(find.text('1. Squat'), findsOneWidget);
      expect(find.text('3 blocs · 24 répétitions au total'), findsOneWidget);
      await tester.tap(find.byTooltip('Plus de répétitions').first);
      await tester.pumpAndSettle();
      expect(find.text('×10'), findsOneWidget); // 8 → next choice, 10
      await tester.tap(find.byTooltip('Retirer le bloc').at(1)); // dips out
      await tester.pumpAndSettle();
      expect(find.text('2. Jump squat', skipOffstage: false), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '60 s'));
      await tester.pumpAndSettle();
      expect(find.text('2 blocs · 18 répétitions au total'), findsOneWidget);
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(find.text('Circuit enregistré comme favori.'), findsOneWidget);
      expect(store.saved?['rest_s'], 60);
      await tester.tap(find.text('Lancer'));
      expect(started?.steps.map((s) => s.isRest ? 'rest' : s.exercise), [
        'squat',
        'rest',
        'jump_squat',
      ]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the favourite is reloaded; the picker offers the builder', (
    tester,
  ) async {
    final store = _Store()
      ..saved = {
        'rest_s': 20,
        'blocks': [
          {'exercise': 'dips', 'reps': 12},
        ],
      };
    await tester.pumpWidget(
      MaterialApp(
        home: CustomCircuitBuilder(
          thresholds: thresholds,
          store: store,
          onStart: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1. Dips'), findsOneWidget);
    expect(find.text('×12'), findsOneWidget);
    expect(find.text('Favori chargé.'), findsOneWidget);
    var custom = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: CircuitPickerScreen(
          thresholds: thresholds,
          open: (_) {},
          onCustom: () => custom++,
        ),
      ),
    );
    await tester.tap(find.text('Créer mon circuit'));
    expect(custom, 1);
  });
}
