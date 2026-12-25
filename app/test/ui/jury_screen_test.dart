// B3: the jury mode finds the recordings made by the app and replays one to the bilan.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/platform/voice.dart';
import 'package:posecoach/ui/jury_screen.dart';

void main() {
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );
  final fixture =
      jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map;

  List<PoseFrame> squat() => [
    for (final row
        in ((fixture['scenarios'] as Map)['squat'] as Map)['frames'] as List)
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

  String encodeCsv(List<PoseFrame> frames) => [
    [
      't',
      for (var i = 0; i < 33; i++)
        for (final axis in const ['x', 'y', 'z', 'v']) '$axis$i',
    ].join(','),
    for (final f in frames)
      [
        f.t,
        for (final p in f.landmarks) ...[p.x, p.y, p.z, p.v],
      ].join(','),
  ].join('\n');

  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('jury'));
  tearDown(() => folder.deleteSync(recursive: true));

  void write(String name, String exercise, {bool context = true}) {
    final frames = squat();
    File('${folder.path}/$name.csv').writeAsStringSync(encodeCsv(frames));
    if (context) {
      File('${folder.path}/$name.json').writeAsStringSync(
        jsonEncode({
          'exercise': exercise,
          'view': 'profil',
          'width': frames.first.width,
          'height': frames.first.height,
        }),
      );
    }
  }

  test('only coached recordings with a context are listed', () async {
    write('a', 'squat');
    write('b', 'adl');
    write('c', 'squat', context: false);
    final found = await findRecordings(folder);
    expect(found.map((r) => r.csv.uri.pathSegments.last), ['a.csv']);
  });

  testWidgets('a recording is replayed through the coach to the bilan', (
    tester,
  ) async {
    await tester.runAsync(() async => write('rec', 'squat'));
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: JuryScreen(
            thresholds: thresholds,
            folder: folder,
            voice: const SilentVoice(),
            speed: 1e6,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.textContaining('Squat'));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await tester.pumpAndSettle();
    expect(find.text('Bilan'), findsOneWidget);
  });
}
