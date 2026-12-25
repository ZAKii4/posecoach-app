// E5: functional tests kept on the phone and compared over time.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/chair_stand.dart';
import 'package:posecoach/session/test_results.dart';

void main() {
  final day = DateTime(2026, 12, 1);
  TestResult chair(int d, int n, {bool arms = false}) => TestResult.chairStand(
    day.add(Duration(days: d)),
    stands: n,
    armsUsed: arms,
  );
  TestResult squat(int d, double knee, {double? shin}) => TestResult.mobility(
    day.add(Duration(days: d)),
    knee: knee,
    shin: shin,
  );

  test('file: kept in order, damaged line skipped, one removed', () async {
    final folder = await Directory.systemTemp.createTemp('tests');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/in/tests.jsonl');
    final store = FileTestResultStore(file);
    expect(await store.load(), isEmpty);
    await store.add(chair(0, 12));
    await store.add(squat(1, 84.5, shin: 31));
    await file.writeAsString('{"test":"x"}\nnot json\n', mode: FileMode.append);
    await store.add(chair(2, 14, arms: true));
    final read = await store.load();
    expect(read.map((r) => r.score), [12, null, 0]);
    expect(
      (read[1].knee, read[1].shin, read[1].trunk),
      (84.5, 31.0, null),
    ); // missing stays missing
    expect(await store.remove(read[0]), isTrue);
    expect(await store.remove(read[0]), isFalse);
    expect((await store.load()).length, 2);
    expect(await file.readAsString(), contains('not json'));
  });

  test('an interrupted chair stand test is not kept', () {
    ChairStandResult r(bool finished) =>
        ChairStandResult(9, false, finished, finished ? 30 : 12);
    expect(TestResult.ofChairStand(r(false), day), isNull);
    expect(TestResult.ofChairStand(r(true), day)!.stands, 9);
    expect(TestResult.ofMobility(null, day), isNull);
  });

  test('series: oldest first, missing left out', () {
    final all = [squat(5, 80), squat(1, 90, shin: 25), chair(3, 11)];
    expect(testSeries(all, TestMetric.knee).map((e) => e.$2), [90, 80]);
    expect(testSeries(all, TestMetric.shin), hasLength(1));
    expect(testSeries(all, TestMetric.stands).single.$2, 11);
  });

  test('change in words; a small angle change is not called progress', () {
    String knee(double a, double b) => changeText(
      testSeries([squat(0, a), squat(1, b)], TestMetric.knee),
      TestMetric.knee,
      5,
    );
    expect(knee(90, 80), '10° plus profond que la dernière fois.');
    expect(knee(80, 92), '12° plus haut que la dernière fois.');
    expect(knee(90, 87), contains('Stable'));
    String stands(int a, int b) => changeText(
      testSeries([chair(0, a), chair(1, b)], TestMetric.stands),
      TestMetric.stands,
      5,
    );
    expect(stands(11, 12), '1 lever de plus que la dernière fois.');
    expect(stands(12, 9), '3 levers de moins que la dernière fois.');
    expect(stands(12, 12), 'Comme la dernière fois.');
    expect(
      changeText([(day, 12)], TestMetric.stands, 5),
      contains('point de départ'),
    );
  });
}
