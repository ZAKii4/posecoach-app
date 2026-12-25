// Studio Pro kit: readable contrasts, finite animations, honest deltas.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/ui/studio_widgets.dart';
import 'package:posecoach/ui/theme.dart';

Widget host(Widget child) => MaterialApp(
  theme: Studio.theme(),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  test(
    'main text keeps 7:1 on cards, and on a HUD pill over a white image',
    () {
      expect(
        contrastRatio(Studio.text, Studio.surface),
        greaterThanOrEqualTo(7),
      );
      expect(
        contrastRatio(Studio.text, Studio.surfaceDeep),
        greaterThanOrEqualTo(7),
      );
      for (final camera in [const Color(0xFFFFFFFF), const Color(0xFF000000)]) {
        final pill = Color.alphaBlend(Studio.hudFill, camera);
        expect(contrastRatio(Studio.text, pill), greaterThanOrEqualTo(7));
      }
      expect(
        contrastRatio(Studio.record, Studio.surface),
        greaterThanOrEqualTo(7),
      );
      expect(
        contrastRatio(Studio.muted, Studio.surface),
        greaterThanOrEqualTo(4.5),
      );
    },
  );

  test('delta badge text: sign, unit spacing, true minus sign', () {
    expect(DeltaBadge.format(5, 'pts'), '+5 pts');
    expect(DeltaBadge.format(7, '°'), '+7°');
    expect(DeltaBadge.format(-12, '%'), '−12 %');
    expect(DeltaBadge.format(0, 'pts'), '±0 pts');
    expect(DeltaBadge.format(1.25, 'cm', decimals: 1), '+1.3 cm');
  });

  test('score colour bands', () {
    expect(scoreColour(92), Studio.good);
    expect(scoreColour(65), Studio.warn);
    expect(scoreColour(20), Studio.bad);
  });

  testWidgets('score ring animates to its value and settles', (tester) async {
    await tester.pumpWidget(host(const ScoreRing(score: 87)));
    expect(find.text('0'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('87'), findsOneWidget);
    expect(find.bySemanticsLabel('Score 87 sur 100'), findsOneWidget);
  });

  testWidgets('an unmeasured score shows a dash, never a number', (
    tester,
  ) async {
    await tester.pumpWidget(host(const ScoreRing(score: null)));
    await tester.pumpAndSettle();
    expect(find.text('–'), findsOneWidget);
    expect(find.bySemanticsLabel('Score non mesuré'), findsOneWidget);
  });

  testWidgets('a lower-is-better delta is green when it goes down', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        const MetricTile(
          label: 'Perte de vitesse',
          value: '8',
          unit: '%',
          delta: DeltaBadge(delta: -4, unit: '%', higherIsBetter: false),
        ),
      ),
    );
    final text = tester.widget<Text>(find.text('−4 %'));
    expect(text.style?.color, Studio.good);
    expect(find.text('PERTE DE VITESSE'), findsOneWidget);
  });

  testWidgets('cards, pills and tiles fit a 375 px wide phone', (tester) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      host(
        const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            StudioCard(tone: StudioTone.record, child: Text('Record')),
            HudPill(icon: Icons.videocam, text: 'Squat · profil · 25 img/s'),
            Row(
              children: [
                Expanded(
                  child: MetricTile(label: 'Répétitions', value: '124'),
                ),
                Expanded(
                  child: MetricTile(label: 'Score', value: '88'),
                ),
                Expanded(
                  child: MetricTile(label: 'Série', value: '5', unit: 'j'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
