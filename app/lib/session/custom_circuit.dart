/// R4+: a circuit built by the user (blocks of squat, dips, jump squat with reps, one rest
/// between blocks), saved locally as the favourite. Choices come from `circuits.builder`.
library;

import 'dart:convert';
import 'dart:io';

import '../core/thresholds.dart';
import 'circuit.dart';

class CircuitBlock {
  const CircuitBlock(this.exercise, this.reps);
  final String exercise;
  final int reps;
}

/// The circuit being edited. Pure: every edit returns nothing and keeps the rules.
class CircuitDraft {
  CircuitDraft(this.thresholds, {List<CircuitBlock>? blocks, int? restS})
    : blocks = blocks ?? [],
      restS = restS ?? _builder(thresholds)['default_rest_s'] as int;

  final Thresholds thresholds;
  final List<CircuitBlock> blocks;
  int restS;

  static Map<String, dynamic> _builder(Thresholds t) =>
      (t.data['circuits'] as Map<String, dynamic>)['builder']
          as Map<String, dynamic>;

  List<int> get repChoices =>
      (_builder(thresholds)['reps'] as List).cast<int>();
  List<int> get restChoices =>
      (_builder(thresholds)['rest_s'] as List).cast<int>();
  int get maxBlocks => _builder(thresholds)['max_blocks'] as int;

  bool get canAdd => blocks.length < maxBlocks;
  bool get canStart => blocks.isNotEmpty;

  void add(String exercise) {
    if (!canAdd) return;
    blocks.add(
      CircuitBlock(exercise, _builder(thresholds)['default_reps'] as int),
    );
  }

  void remove(int index) => blocks.removeAt(index);

  /// Moves a block to its final position (`onReorderItem` convention).
  void move(int oldIndex, int newIndex) =>
      blocks.insert(newIndex, blocks.removeAt(oldIndex));

  /// One step up or down the reps choices.
  void stepReps(int index, int direction) {
    final choices = repChoices;
    final now = choices.indexOf(blocks[index].reps);
    final next = (now < 0 ? 0 : now + direction).clamp(0, choices.length - 1);
    blocks[index] = CircuitBlock(blocks[index].exercise, choices[next]);
  }

  Circuit toCircuit({String name = 'Mon circuit', String view = 'profil'}) =>
      Circuit('custom', name, view, [
        for (var i = 0; i < blocks.length; i++) ...[
          if (i > 0 && restS > 0) CircuitStep.rest(restS),
          CircuitStep.exercise(blocks[i].exercise, blocks[i].reps),
        ],
      ]);

  Map<String, dynamic> toJson() => {
    'rest_s': restS,
    'blocks': [
      for (final b in blocks) {'exercise': b.exercise, 'reps': b.reps},
    ],
  };

  factory CircuitDraft.fromJson(Thresholds t, Map<String, dynamic> j) =>
      CircuitDraft(
        t,
        restS: j['rest_s'] as int,
        blocks: [
          for (final b in (j['blocks'] as List).cast<Map<String, dynamic>>())
            CircuitBlock(b['exercise'] as String, b['reps'] as int),
        ],
      );
}

/// Where the favourite custom circuit is kept.
abstract class CircuitStore {
  Future<Map<String, dynamic>?> load();
  Future<void> save(Map<String, dynamic> json);
}

class FileCircuitStore implements CircuitStore {
  FileCircuitStore(this.file);
  final File file;

  @override
  Future<Map<String, dynamic>?> load() async {
    if (!await file.exists()) return null;
    try {
      return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    } on Object {
      return null; // a damaged file must not break the screen
    }
  }

  /// Atomic: written beside, then renamed over the old one.
  @override
  Future<void> save(Map<String, dynamic> json) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(json), flush: true);
    await tmp.rename(file.path);
  }
}
