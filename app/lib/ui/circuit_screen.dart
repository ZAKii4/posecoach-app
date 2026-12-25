/// R4: guided circuits. The picker lists the programs of `circuits` in thresholds.json; the
/// circuit screen chains the exercises (each one a normal coached session that ends itself at
/// its target), announces each step by voice, counts the rests down, and ends on a
/// consolidated bilan.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/thresholds.dart';
import '../platform/voice.dart';
import '../session/advice.dart';
import '../session/circuit.dart';
import '../session/frame_source.dart';
import '../session/history.dart';
import '../session/settings.dart';
import '../session/session_controller.dart';
import 'charts.dart';
import 'session_screen.dart';
import 'studio_widgets.dart';
import 'theme.dart';
import 'wide_layout.dart';

/// Builds the coached session of one exercise step; it must call `done` with its bilan.
typedef StepSessionBuilder = Widget Function(
  CircuitStep step,
  String view,
  void Function(SessionSummary summary) done,
);

String stepText(CircuitStep s) => s.isRest
    ? 'repos ${s.restS} s'
    : '${exerciseLabels[s.exercise] ?? s.exercise} ×${s.reps}';

/// One colour per exercise, shared by the circuit strips.
const exerciseColours = {
  'squat': Studio.accent,
  'dips': Studio.info,
  'jump_squat': Studio.record,
};

/// The circuit at a glance: one segment per exercise block, as wide as its repetitions,
/// coloured by exercise; a rest is a thin gap.
class CircuitStrip extends StatelessWidget {
  const CircuitStrip({super.key, required this.circuit, this.current});

  final Circuit circuit;

  /// During a run: index of the step in progress. Steps after it are faded, the
  /// current one is outlined; null: every step at full colour.
  final int? current;

  @override
  Widget build(BuildContext context) => Semantics(
    label: circuit.steps.map(stepText).join(', '),
    excludeSemantics: true,
    child: SizedBox(
      height: 10,
      child: Row(
        // Stretch: an empty box in a row would otherwise be 0 high.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, step) in circuit.steps.indexed)
            if (step.isRest)
              const SizedBox(width: 4)
            else
              Expanded(
                flex: step.reps,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: (exerciseColours[step.exercise] ?? Studio.muted)
                        .withValues(
                          alpha: current != null && i > current! ? 0.3 : 1,
                        ),
                    borderRadius: BorderRadius.circular(999),
                    border: i == current
                        ? Border.all(color: Studio.text, width: 2)
                        : null,
                  ),
                ),
              ),
        ],
      ),
    ),
  );
}

class CircuitPickerScreen extends StatelessWidget {
  const CircuitPickerScreen({
    super.key,
    required this.thresholds,
    required this.open,
    this.onCustom,
  });

  final Thresholds thresholds;

  /// Opens the custom circuit builder; null hides it.
  final VoidCallback? onCustom;

  /// Opens the circuit screen of the chosen program.
  final void Function(Circuit circuit) open;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Circuits guidés')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (onCustom != null)
          Card(
            color: Studio.surfaceHigh,
            child: ListTile(
              leading: const Icon(Icons.tune_rounded, color: Studio.record),
              title: const Text('Créer mon circuit'),
              subtitle: const Text('Blocs, répétitions et repos sur mesure'),
              trailing: const Icon(Icons.chevron_right),
              onTap: onCustom,
            ),
          ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 12,
          children: [
            for (final e in exerciseColours.entries)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: e.value,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    exerciseLabels[e.key] ?? e.key,
                    style: const TextStyle(color: Studio.muted, fontSize: 12),
                  ),
                ],
              ),
          ],
        ),
        for (final c in Circuit.all(thresholds))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: StudioCard(
              onTap: () => open(c),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          c.name,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        '${c.totalReps} rép.',
                        style: const TextStyle(
                          color: Studio.accent,
                          fontWeight: FontWeight.w700,
                          fontFeatures: Studio.tabular,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  CircuitStrip(circuit: c),
                  const SizedBox(height: 8),
                  Text(
                    c.steps.map(stepText).join(' · '),
                    style: const TextStyle(color: Studio.muted, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

enum CircuitPhase { transition, exercise, rest, finished }

class CircuitScreen extends StatefulWidget {
  const CircuitScreen({
    super.key,
    required this.circuit,
    required this.thresholds,
    this.source,
    this.voice = const SilentVoice(),
    this.history,
    this.sessionBuilder,
    this.settings = const AppSettings(),
  });

  /// The user's settings, applied to every exercise session of the circuit.
  final AppSettings settings;

  final Circuit circuit;
  final Thresholds thresholds;

  /// A new camera source per exercise (each session stops its own).
  final FrameSource Function()? source;
  final Voice voice;
  final HistoryStore? history;

  /// Tests replace the camera session; null: a real [SessionScreen].
  final StepSessionBuilder? sessionBuilder;

  @override
  State<CircuitScreen> createState() => _CircuitScreenState();
}

class _CircuitScreenState extends State<CircuitScreen> {
  late final CircuitRun _run = CircuitRun(widget.circuit);
  CircuitPhase _phase = CircuitPhase.transition;
  int _remaining = 0;
  Timer? _timer;

  int get _transitionS =>
      widget.thresholds.value('circuits', 'transition_s').round();

  @override
  void initState() {
    super.initState();
    _enter(afterRest: false);
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.voice.stop();
    super.dispose();
  }

  String _say(CircuitStep s) =>
      '${exerciseLabels[s.exercise] ?? s.exercise}, ${s.reps} répétitions';

  void _countdown(int seconds, VoidCallback end) {
    _timer?.cancel();
    _remaining = seconds;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _remaining--);
      if (_remaining <= 0) {
        t.cancel();
        end();
      }
    });
  }

  void _enter({required bool afterRest}) {
    final step = _run.current;
    if (step == null) {
      _timer?.cancel();
      _phase = CircuitPhase.finished;
      widget.voice.speak('Circuit terminé. Bravo !');
      HapticFeedback.heavyImpact();
      return;
    }
    if (step.isRest) {
      _phase = CircuitPhase.rest;
      final next = _run.nextExercise;
      widget.voice.speak(
        'Repos ${step.restS} secondes.'
        '${next == null ? '' : ' Prochain exercice : ${_say(next)}.'}',
      );
      _countdown(step.restS, () => setState(() => _endRest(step.restS)));
    } else if (afterRest) {
      _phase = CircuitPhase.exercise;
      widget.voice.speak('C’est parti : ${_say(step)} !');
    } else {
      _phase = CircuitPhase.transition;
      widget.voice.speak('Prochain exercice : ${_say(step)}.');
      _countdown(
        _transitionS,
        () => setState(() => _phase = CircuitPhase.exercise),
      );
    }
  }

  void _endRest(int restedS) {
    _timer?.cancel();
    _run.complete(restedS: restedS.toDouble());
    _enter(afterRest: true);
  }

  void _exerciseDone(SessionSummary summary) {
    if (!mounted) return;
    setState(() {
      _run.complete(summary: summary);
      _enter(afterRest: false);
    });
  }

  /// One camera per exercise, whatever the number of rebuilds (turning the phone is one).
  FrameSource? _source;
  int? _sourceStep;

  FrameSource _sourceFor(int step) {
    if (_sourceStep != step) {
      _sourceStep = step;
      _source = widget.source!();
    }
    return _source!;
  }

  Widget _session(CircuitStep step) {
    final builder = widget.sessionBuilder;
    if (builder != null) {
      return builder(step, widget.circuit.view, _exerciseDone);
    }
    return SessionScreen(
      key: ValueKey(_run.index),
      thresholds: widget.thresholds,
      exercise: step.exercise!,
      view: widget.circuit.view,
      source: _sourceFor(_run.index),
      voice: widget.voice,
      history: widget.history,
      settings: widget.settings,
      plan: WorkoutPlan(targetReps: step.reps),
      onFinished: _exerciseDone,
    );
  }

  Widget _big(String title, String subtitle, {Widget? action}) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 22, color: Studio.muted),
          ),
          const SizedBox(height: 8),
          Text('$_remaining', style: Studio.counter),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20),
          ),
          if (action != null) ...[const SizedBox(height: 16), action],
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final step = _run.current;
    final total = widget.circuit.steps.length;
    final body = switch (_phase) {
      CircuitPhase.finished => CircuitSummaryView(
        run: _run,
        thresholds: widget.thresholds,
      ),
      CircuitPhase.exercise => _session(step!),
      CircuitPhase.transition => _big('Prépare-toi', stepText(step!)),
      CircuitPhase.rest => _big(
        'Repos',
        _run.nextExercise == null
            ? ''
            : 'Ensuite : ${stepText(_run.nextExercise!)}',
        action: OutlinedButton(
          onPressed: () => setState(() => _endRest(step!.restS - _remaining)),
          child: const Text('Passer le repos'),
        ),
      ),
    };
    // A phone in landscape is short: the exercise takes the whole height. The key keeps the running
    // session (camera, count) when the bars above it disappear.
    final full = _phase == CircuitPhase.exercise && isShort(context);
    return Scaffold(
      appBar: full ? null : AppBar(title: Text(widget.circuit.name)),
      body: Column(
        children: [
          if (!full)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        key: const Key('circuit_progress'),
                        value: _run.progress,
                        minHeight: 10,
                        color: Studio.accent,
                        backgroundColor: Studio.surfaceHigh,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    _run.done ? 'Terminé' : 'Étape ${_run.index + 1}/$total',
                    style: const TextStyle(fontFeatures: Studio.tabular),
                  ),
                ],
              ),
            ),
          if (!_run.done && !full)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: CircuitStrip(
                key: const Key('circuit_strip'),
                circuit: widget.circuit,
                current: _run.index,
              ),
            ),
          Expanded(key: const Key('circuit_body'), child: body),
        ],
      ),
    );
  }
}

/// The consolidated bilan of a circuit: totals, one line per exercise, the radar.
class CircuitSummaryView extends StatelessWidget {
  const CircuitSummaryView({
    super.key,
    required this.run,
    required this.thresholds,
  });

  final CircuitRun run;
  final Thresholds thresholds;

  @override
  Widget build(BuildContext context) {
    final t = run.totals;
    final minutes = (t.seconds / 60).floor();
    final seconds = (t.seconds % 60).round();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Bilan du circuit',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          '${t.counted} répétitions sur ${t.target} visées',
          style: const TextStyle(fontSize: 22),
        ),
        Text(
          'Durée totale : $minutes min ${seconds.toString().padLeft(2, '0')} s',
        ),
        if (t.meanScore?.total case final total?)
          Text('Score moyen : ${total.round()} / 100'),
        if (t.atypical > 0) Text('Répétitions atypiques : ${t.atypical}'),
        const SizedBox(height: 12),
        for (final (step, s) in run.results)
          ListTile(
            dense: true,
            leading: Icon(
              s.counted >= step.reps ? Icons.check_circle : Icons.timelapse,
              color: s.counted >= step.reps ? Studio.good : Studio.warn,
            ),
            title: Text(
              '${exerciseLabels[step.exercise] ?? step.exercise} : '
              '${s.counted}/${step.reps}',
            ),
            subtitle: s.mainError == null
                ? null
                : Text(advice[s.mainError] ?? s.mainError!),
          ),
        if (t.meanScore case final score?) ...[
          const SizedBox(height: 12),
          SizedBox(
            key: const Key('circuit_radar'),
            height: 220,
            child: CustomPaint(
              size: Size.infinite,
              painter: RadarPainter(score.parts),
            ),
          ),
        ],
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Retour à l’accueil'),
        ),
      ],
    );
  }
}
