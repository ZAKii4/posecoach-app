// Studio settings and the 3-step placement guide.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/coaching/voice_coach.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/platform/voice.dart';
import 'package:posecoach/session/emergency_contact.dart';
import 'package:posecoach/session/settings.dart';
import 'package:posecoach/ui/home_screen.dart';
import 'package:posecoach/ui/onboarding_screen.dart';
import 'package:posecoach/ui/settings_screen.dart';
import 'package:posecoach/ui/theme.dart';

final thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

void main() {
  test('verbosity filters the coaching cues', () {
    expect(cueAllowed(CueKind.safety, Verbosity.minimal), isTrue);
    expect(cueAllowed(CueKind.posture, Verbosity.minimal), isTrue);
    expect(cueAllowed(CueKind.depth, Verbosity.minimal), isFalse);
    expect(cueAllowed(CueKind.encouragement, Verbosity.minimal), isFalse);
    for (final kind in CueKind.values) {
      expect(cueAllowed(kind, Verbosity.standard), isTrue);
      expect(cueAllowed(kind, Verbosity.pro), isTrue);
    }
  });

  test('settings survive JSON, damaged values fall back one by one', () {
    const s = AppSettings(
      verbosity: Verbosity.pro,
      speechRate: 0.6,
      countdownS: 5,
      hudLeft: false,
      onboarded: true,
      weeklyReps: 200,
    );
    final back = AppSettings.fromJson(s.toJson());
    expect(back.weeklyReps, 200);
    expect(AppSettings.fromJson(const {}).haptics, isTrue);
    expect(
      AppSettings.fromJson(const AppSettings(haptics: false).toJson()).haptics,
      isFalse,
    );
    expect(AppSettings.fromJson(const {}).weeklyReps, 0);
    expect(back.verbosity, Verbosity.pro);
    expect(back.speechRate, 0.6);
    expect(back.countdownS, 5);
    expect(back.hudLeft, isFalse);
    expect(back.onboarded, isTrue);
    final damaged = AppSettings.fromJson({
      'verbosity': 'loud',
      'hud_left': 3 == 4,
    });
    expect(damaged.verbosity, Verbosity.standard);
    expect(damaged.hudLeft, isFalse);
    expect(damaged.countdownS, isNull);
  });

  test('the settings file is written atomically and read back', () async {
    final dir = await Directory.systemTemp.createTemp('settings');
    addTearDown(() => dir.delete(recursive: true));
    final store = FileSettingsStore(File('${dir.path}/settings.json'));
    expect((await store.load()).verbosity, Verbosity.standard);
    await store.save(const AppSettings(verbosity: Verbosity.minimal));
    expect((await store.load()).verbosity, Verbosity.minimal);
    expect(File('${dir.path}/settings.json.tmp').existsSync(), isFalse);
  });

  for (final size in const [Size(375, 667), Size(430, 932)]) {
    testWidgets('settings at ${size.width.round()} px save every change', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = MemorySettingsStore();
      final contacts = MemoryContactStore();
      await tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: SettingsScreen(
            thresholds: thresholds,
            store: store,
            contacts: contacts,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Coach Pro'));
      await tester.pumpAndSettle();
      expect(store.settings.verbosity, Verbosity.pro);
      expect(find.textContaining('tempo de chaque répétition'), findsOneWidget);
      await tester.tap(find.text('Rapide'));
      await tester.pumpAndSettle();
      expect(store.settings.speechRate, 0.6);
      await tester.tap(find.text('5 s'));
      await tester.pumpAndSettle();
      expect(store.settings.countdownS, 5);
      await tester.scrollUntilVisible(
        find.text('200 rép.'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('200 rép.'));
      await tester.pumpAndSettle();
      expect(store.settings.weeklyReps, 200);
      await tester.scrollUntilVisible(
        find.text('Compteur à gauche'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Compteur à gauche'));
      await tester.pumpAndSettle();
      expect(store.settings.hudLeft, isFalse);
      await tester.tap(find.text('Vibrations'));
      await tester.pumpAndSettle();
      expect(store.settings.haptics, isFalse);
      await tester.scrollUntilVisible(
        find.text('Enregistrer'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '06 12 34 56 78');
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(contacts.number, '0612345678');
      await tester.scrollUntilVisible(
        find.textContaining('Aucune image de la caméra'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('n’envoie rien'), findsOneWidget);
      // The closed Google component is disclosed, not hidden behind our own code.
      expect(find.textContaining('composant ML Kit de Google'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('placement guide at ${size.width.round()} px: 3 steps', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var done = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: OnboardingScreen(onDone: () => done++),
        ),
      );
      for (var i = 0; i < onboardingSteps.length; i++) {
        expect(find.text(onboardingSteps[i].title), findsOneWidget);
        expect(find.text('Étape ${i + 1} / 3'), findsOneWidget);
        await tester.tap(find.text(i == 2 ? 'C’est compris' : 'Suivant'));
        await tester.pumpAndSettle();
      }
      expect(done, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the home offers the guide until it is seen', (tester) async {
    final store = MemorySettingsStore();
    await tester.pumpWidget(
      MaterialApp(
        theme: Studio.theme(),
        home: HomeScreen(thresholds: thresholds, settings: store),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Pose ton iPhone en 3 étapes'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Suivant'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('C’est compris'));
    await tester.pumpAndSettle();
    expect(store.settings.onboarded, isTrue);
    expect(find.textContaining('Pose ton iPhone en 3 étapes'), findsNothing);
    expect(find.byTooltip('Réglages'), findsOneWidget);
  });

  testWidgets('"Écouter" plays a sample at the chosen rate', (tester) async {
    final heard = <(double, String)>[];
    final store = MemorySettingsStore();
    await tester.pumpWidget(
      MaterialApp(
        theme: Studio.theme(),
        home: SettingsScreen(
          thresholds: thresholds,
          store: store,
          voiceFor: (rate) => _Voice(rate, heard),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Écouter'));
    await tester.pump();
    expect(heard.single.$1, 0.4);
    expect(heard.single.$2, startsWith('Descendez plus bas.'));
  });
}

class _Voice implements Voice {
  _Voice(this.rate, this.heard);
  final double rate;
  final List<(double, String)> heard;
  @override
  Future<void> speak(String sentence) async => heard.add((rate, sentence));
  @override
  Future<void> stop() async {}
}
