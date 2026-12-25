// Custom circuit builder: add, remove, reorder, reps steps, rests, save and reload.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/custom_circuit.dart';

final thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

void main() {
  test('blocks get the default reps, with one rest between blocks', () {
    final d = CircuitDraft(thresholds)
      ..add('squat')
      ..add('dips')
      ..add('jump_squat');
    final c = d.toCircuit();
    expect(c.steps.length, 5);
    expect(c.steps[1].isRest, isTrue);
    expect(c.steps[1].restS, d.restS);
    expect(c.exercises.map((s) => s.exercise), ['squat', 'dips', 'jump_squat']);
    expect(c.totalReps, 3 * (d.blocks.first.reps));
    d.restS = 0;
    expect(d.toCircuit().steps.length, 3); // no rest step of 0 s
  });

  test('a block moves to its final position', () {
    final d = CircuitDraft(thresholds)
      ..add('squat')
      ..add('dips')
      ..add('jump_squat');
    d.move(0, 2); // squat to the end
    expect(d.blocks.map((b) => b.exercise), ['dips', 'jump_squat', 'squat']);
    d.move(2, 0);
    expect(d.blocks.map((b) => b.exercise), ['squat', 'dips', 'jump_squat']);
    d.remove(1);
    expect(d.blocks.map((b) => b.exercise), ['squat', 'jump_squat']);
  });

  test('reps move along the configured choices and stay in range', () {
    final d = CircuitDraft(thresholds)..add('squat');
    final choices = d.repChoices;
    final start = choices.indexOf(d.blocks.single.reps);
    d.stepReps(0, 1);
    expect(d.blocks.single.reps, choices[start + 1]);
    for (var i = 0; i < 20; i++) {
      d.stepReps(0, 1);
    }
    expect(d.blocks.single.reps, choices.last);
    for (var i = 0; i < 20; i++) {
      d.stepReps(0, -1);
    }
    expect(d.blocks.single.reps, choices.first);
  });

  test('no more blocks than the configured maximum', () {
    final d = CircuitDraft(thresholds);
    for (var i = 0; i < 50; i++) {
      d.add('squat');
    }
    expect(d.blocks.length, d.maxBlocks);
    expect(d.canAdd, isFalse);
    expect(CircuitDraft(thresholds).canStart, isFalse);
  });

  test('the favourite survives a save and a reload, atomically', () async {
    final dir = await Directory.systemTemp.createTemp('circuit');
    addTearDown(() => dir.delete(recursive: true));
    final store = FileCircuitStore(File('${dir.path}/circuit.json'));
    expect(await store.load(), isNull);
    final d = CircuitDraft(thresholds, restS: 45)
      ..add('dips')
      ..add('squat');
    await store.save(d.toJson());
    final back = CircuitDraft.fromJson(thresholds, (await store.load())!);
    expect(back.restS, 45);
    expect(back.blocks.map((b) => (b.exercise, b.reps)), [
      ('dips', d.blocks[0].reps),
      ('squat', d.blocks[1].reps),
    ]);
    expect(File('${dir.path}/circuit.json.tmp').existsSync(), isFalse);
    await File('${dir.path}/circuit.json').writeAsString('{broken');
    expect(await store.load(), isNull);
  });
}
