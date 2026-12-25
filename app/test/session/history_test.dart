// Lot 1, F1: session history kept on the phone, numbers of the bilan only.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/tempo.dart';
import 'package:posecoach/session/history.dart';
import 'package:posecoach/session/session_controller.dart';

SessionSummary _summary({
  String exercise = 'squat',
  int counted = 8,
  double? jump,
  double? regularity,
}) => SessionSummary(
  exercise: exercise,
  counted: counted,
  attempts: counted + 1,
  errorCounts: const {'depth': 2, 'trunk': 1},
  seconds: 95,
  maxLossPct: 12.5,
  fatigueAlerts: 0,
  bestJumpM: jump,
  meanRegularity: regularity,
  meanTempo: const RepTempo(0.5, 0.1, 0.7, 50, 115),
  strict: true,
  targetReps: 8,
  setCounts: const [8, 8, 6],
  bestStreak: 2,
);

void main() {
  test('an entry survives a round trip through JSON', () {
    final entry = HistoryEntry.of(
      _summary(jump: 0.31),
      DateTime(2026, 12, 23, 18, 5),
      'profil',
    );
    final back = HistoryEntry.fromJson(entry.toJson());
    expect(back.date, DateTime(2026, 12, 23, 18, 5));
    expect(back.exercise, 'squat');
    expect(back.view, 'profil');
    expect(back.counted, 8);
    expect(back.setCounts, [8, 8, 6]);
    expect(back.meanRangeDeg, 115);
    expect(back.tempo, '0.5-0.1-0.7');
    expect(back.bestJumpM, 0.31);
    expect(back.mainError, 'depth');
    expect(back.strict, isTrue);
  });

  test(
    'the file store appends one line per session and skips damaged lines',
    () async {
      final dir = await Directory.systemTemp.createTemp('history');
      addTearDown(() => dir.delete(recursive: true));
      final store = FileHistoryStore(File('${dir.path}/history.jsonl'));
      expect(await store.load(), isEmpty);
      await store.add(
        HistoryEntry.of(_summary(counted: 5), DateTime(2026, 12, 23), 'profil'),
      );
      await File('${dir.path}/history.jsonl')
          .writeAsString('not json\n', mode: FileMode.append);
      await store.add(
        HistoryEntry.of(_summary(counted: 7), DateTime(2026, 12, 24), 'face'),
      );
      final entries = await store.load();
      expect(entries.map((e) => e.counted), [5, 7]);
    },
  );

  test(
    'remove: one matching session only, damaged lines kept, atomic',
    () async {
      final dir = await Directory.systemTemp.createTemp('history');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/history.jsonl');
      final store = FileHistoryStore(file);
      final a = HistoryEntry.of(
        _summary(counted: 5),
        DateTime(2026, 12, 23),
        'profil',
      );
      final b = HistoryEntry.of(
        _summary(counted: 7),
        DateTime(2026, 12, 24),
        'face',
      );
      await store.add(a);
      await file.writeAsString('not json\n', mode: FileMode.append);
      await store.add(b);
      await store.add(b); // the same session saved twice by mistake
      expect(await store.remove(b), isTrue);
      expect((await store.load()).map((e) => e.counted), [5, 7]);
      expect(file.readAsStringSync(), contains('not json'));
      expect(File('${file.path}.tmp').existsSync(), isFalse);
      final other = HistoryEntry.of(
        _summary(counted: 9),
        DateTime(2026, 1, 1),
        'face',
      );
      expect(await store.remove(other), isFalse);
      expect(await store.remove(a), isTrue);
      expect(await store.remove(b), isTrue);
      expect(await store.load(), isEmpty);
      expect(file.readAsStringSync(), 'not json\n');
    },
  );

  test('history CSV: oldest first, empty cells for unmeasured values', () {
    final csv = historyCsv([
      HistoryEntry.of(_summary(counted: 7), DateTime(2026, 12, 24, 9), 'face'),
      HistoryEntry.of(
        _summary(counted: 5, jump: 0.31),
        DateTime(2026, 12, 23, 9),
        'profil',
      ),
    ]);
    final lines = csv.trim().split('\n');
    expect(lines.first, startsWith('date,exercise,view,counted,attempts'));
    expect(lines, hasLength(3));
    expect(lines[1], startsWith('2026-12-23T09:00:00.000,squat,profil,5,6,'));
    expect(lines[2], contains(',face,7,8,'));
    final header = lines.first.split(',');
    final jumpColumn = header.indexOf('best_jump_m');
    expect(lines[1].split(',')[jumpColumn], '0.31');
    expect(lines[2].split(',')[jumpColumn], ''); // not measured: empty, not 0
  });

  test('a session without any attempt is not worth keeping', () {
    const empty = SessionSummary(
      exercise: 'squat',
      counted: 0,
      attempts: 0,
      errorCounts: {},
      seconds: 3,
    );
    expect(worthKeeping(empty), isFalse);
    expect(
      worthKeeping(_summary(counted: 0)),
      isTrue,
    ); // attempts but nothing counted
  });

  test(
    'records per exercise: most repetitions, best jump, best regularity',
    () {
      final day = DateTime(2026, 12, 20);
      final entries = [
        HistoryEntry.of(_summary(counted: 6, regularity: 80), day, 'profil'),
        HistoryEntry.of(
          _summary(counted: 9, regularity: 75),
          day.add(const Duration(days: 1)),
          'profil',
        ),
        HistoryEntry.of(
          _summary(exercise: 'jump_squat', counted: 5, jump: 0.28),
          day,
          'profil',
        ),
        HistoryEntry.of(
          _summary(exercise: 'jump_squat', counted: 4, jump: 0.33),
          day,
          'profil',
        ),
      ];
      final squat = recordsOf(entries, 'squat');
      expect(squat.sessions, 2);
      expect(squat.mostReps, 9);
      expect(squat.bestRegularity, 80);
      expect(squat.bestJumpM, isNull);
      expect(recordsOf(entries, 'jump_squat').bestJumpM, 0.33);
      expect(recordsOf(entries, 'dips').sessions, 0);
    },
  );

  test('the newest session comes first in the list', () {
    final entries = [
      HistoryEntry.of(_summary(counted: 1), DateTime(2026, 12, 20), 'profil'),
      HistoryEntry.of(_summary(counted: 2), DateTime(2026, 12, 22), 'profil'),
      HistoryEntry.of(_summary(counted: 3), DateTime(2026, 12, 21), 'profil'),
    ];
    expect(newestFirst(entries).map((e) => e.counted), [2, 3, 1]);
  });
}
