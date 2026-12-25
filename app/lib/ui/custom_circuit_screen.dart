/// R4+: build a circuit in a few taps (add, reorder, remove blocks; reps; one rest between
/// blocks), start it at once, or keep it as the favourite.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/thresholds.dart';
import '../session/circuit.dart';
import '../session/custom_circuit.dart';
import 'session_screen.dart' show exerciseLabels;
import 'studio_widgets.dart';
import 'theme.dart';

class CustomCircuitBuilder extends StatefulWidget {
  const CustomCircuitBuilder({
    super.key,
    required this.thresholds,
    required this.onStart,
    this.store,
  });

  final Thresholds thresholds;
  final void Function(Circuit circuit) onStart;

  /// Where the favourite is kept; null: nothing is saved (tests, no storage).
  final CircuitStore? store;

  @override
  State<CustomCircuitBuilder> createState() => _CustomCircuitBuilderState();
}

class _CustomCircuitBuilderState extends State<CustomCircuitBuilder> {
  late CircuitDraft _draft = CircuitDraft(widget.thresholds);
  String? _message;

  @override
  void initState() {
    super.initState();
    _loadFavourite();
  }

  Future<void> _loadFavourite() async {
    final json = await widget.store?.load();
    if (json == null || !mounted) return;
    try {
      final draft = CircuitDraft.fromJson(widget.thresholds, json);
      setState(() {
        _draft = draft;
        _message = 'Favori chargé.';
      });
    } on Object {
      // A favourite from an older version: start from an empty circuit.
    }
  }

  Future<void> _save() async {
    final store = widget.store;
    if (store == null) return;
    await store.save(_draft.toJson());
    HapticFeedback.mediumImpact();
    if (mounted) setState(() => _message = 'Circuit enregistré comme favori.');
  }

  void _edit(VoidCallback change) {
    HapticFeedback.selectionClick();
    setState(() {
      change();
      _message = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    final circuit = draft.toCircuit();
    return Scaffold(
      appBar: AppBar(title: const Text('Mon circuit')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: StudioCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'AJOUTER UN BLOC',
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 0.8,
                        color: Studio.muted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final e in exerciseLabels.entries)
                          ActionChip(
                            avatar: const Icon(Icons.add_rounded, size: 18),
                            label: Text(e.value),
                            onPressed: draft.canAdd
                                ? () => _edit(() => draft.add(e.key))
                                : null,
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'REPOS ENTRE LES BLOCS',
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 0.8,
                        color: Studio.muted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final s in draft.restChoices)
                          ChoiceChip(
                            label: Text(s == 0 ? 'Sans repos' : '$s s'),
                            selected: draft.restS == s,
                            onSelected: (_) => _edit(() => draft.restS = s),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: draft.blocks.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Ajoute un premier bloc : squat, dips ou jump squat.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Studio.muted),
                        ),
                      ),
                    )
                  : ReorderableListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      itemCount: draft.blocks.length,
                      onReorderItem: (a, b) => _edit(() => draft.move(a, b)),
                      itemBuilder: (context, i) {
                        final block = draft.blocks[i];
                        return Padding(
                          key: ObjectKey(block),
                          padding: const EdgeInsets.only(bottom: 8),
                          child: StudioCard(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: Row(
                              children: [
                                ReorderableDragStartListener(
                                  index: i,
                                  child: const Icon(
                                    Icons.drag_indicator_rounded,
                                    color: Studio.muted,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${i + 1}. ${exerciseLabels[block.exercise]}',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Moins de répétitions',
                                  onPressed: () =>
                                      _edit(() => draft.stepReps(i, -1)),
                                  icon: const Icon(Icons.remove_rounded),
                                ),
                                Text(
                                  '×${block.reps}',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: Studio.tabular,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Plus de répétitions',
                                  onPressed: () =>
                                      _edit(() => draft.stepReps(i, 1)),
                                  icon: const Icon(Icons.add_rounded),
                                ),
                                IconButton(
                                  tooltip: 'Retirer le bloc',
                                  onPressed: () => _edit(() => draft.remove(i)),
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    color: Studio.bad,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                children: [
                  Text(
                    _message ??
                        '${draft.blocks.length} bloc${draft.blocks.length > 1 ? 's' : ''} · '
                            '${circuit.totalReps} répétitions au total',
                    style: const TextStyle(color: Studio.muted),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (widget.store != null) ...[
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: draft.canStart ? _save : null,
                            icon: const Icon(Icons.star_outline_rounded),
                            label: const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('Enregistrer'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: draft.canStart
                              ? () => widget.onStart(circuit)
                              : null,
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('Lancer'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
