import 'package:material_ui/material_ui.dart';

import '../core/thresholds.dart';
import '../recognition/exercise_classifier.dart';
import '../platform/voice.dart';
import '../session/frame_source.dart';
import '../session/emergency_contact.dart';
import '../session/history.dart';
import '../session/dashboard.dart';
import '../session/circuit.dart';
import '../session/custom_circuit.dart';
import 'circuit_screen.dart';
import 'custom_circuit_screen.dart';
import '../session/settings.dart';
import '../session/test_results.dart';
import 'dashboard_header.dart';
import 'onboarding_screen.dart';
import 'settings_screen.dart';
import 'studio_widgets.dart';
import 'exercise_preview.dart';
import 'demo_screen.dart';
import 'history_screen.dart';
import 'performance_test_screen.dart';
import '../session/progression.dart';
import '../session/session_controller.dart';
import 'lab_screen.dart';
import 'session_screen.dart';
import 'surveillance_screen.dart';
import 'test_progress_screen.dart';
import 'theme.dart';

/// Entry point: choose the exercise and the camera view, then train, watch or record.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.thresholds,
    this.history,
    this.tests,
    this.camera,
    this.contacts,
    this.model,
    this.jury,
    this.circuits,
    this.settings,
    this.exportCsv,
  });

  /// Writes the history CSV (Files > PoseCoach > exports); null: no export button.
  final Future<String> Function(String csv)? exportCsv;

  /// Studio settings (verbosity, voice rate, countdown, HUD side); null: defaults, not saved.
  final SettingsStore? settings;

  /// R4+: where the favourite custom circuit is kept.
  final CircuitStore? circuits;

  /// A6: exercise classifier for "Détection auto"; null hides the mode.
  final ExerciseModel? model;

  /// B3: the jury demo (a real recording replayed); null hides it.
  final Widget Function()? jury;

  /// F11: the emergency contact, for the fall surveillance.
  final ContactStore? contacts;

  /// Where session images come from; null: the iPhone camera (tests pass a replay).
  final FrameSource Function()? camera;

  final Thresholds thresholds;

  /// F1: where finished sessions are kept; null keeps nothing (tests).
  final HistoryStore? history;

  /// E5: results of the functional tests; null hides their follow-up.
  final TestResultStore? tests;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _exercise = 'squat';
  String _view = 'profil';
  bool _strict = false;

  /// Null target: one open set, ended with "Terminer".
  int? _target;
  int _sets = 1, _rest = 60;
  bool _planReady = false;
  List<HistoryEntry> _past = const [];
  AppSettings _settings = const AppSettings();
  late final SettingsStore _settingsStore =
      widget.settings ?? MemorySettingsStore();

  @override
  void initState() {
    super.initState();
    _reloadHistory();
    _reloadSettings();
  }

  Future<void> _reloadSettings() async {
    final s = await _settingsStore.load();
    if (mounted) setState(() => _settings = s);
  }

  void _openGuide() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => OnboardingScreen(
        onDone: () async {
          final next = _settings.copyWith(onboarded: true);
          await _settingsStore.save(next);
          if (!context.mounted) return;
          Navigator.of(context).pop();
          if (mounted) setState(() => _settings = next);
        },
      ),
    ),
  );

  /// F10: the suggestion follows the newest sessions, so reload after each one.
  Future<void> _reloadHistory() async {
    final store = widget.history;
    if (store == null) return;
    try {
      final entries = await store.load();
      if (mounted) setState(() => _past = entries);
    } on Object {
      // No history: no suggestion.
    }
  }

  void _loadDefaults() {
    if (_planReady) return;
    _planReady = true;
    final d = WorkoutPlan.defaults(widget.thresholds);
    _target = d.targetReps;
    _sets = d.sets;
    _rest = d.restS;
  }

  Widget _choice<T>(
    String label,
    T value,
    List<(T, String)> items,
    void Function(T) set,
  ) => Row(
    children: [
      Expanded(child: Text(label)),
      DropdownButton<T>(
        value: value,
        items: [
          for (final (v, text) in items)
            DropdownMenuItem(value: v, child: Text(text)),
        ],
        onChanged: (v) => setState(() => set(v as T)),
      ),
    ],
  );

  /// A preset is shown selected when the current settings are exactly its plan.
  bool _matches(WorkoutPlan plan) =>
      plan.targetReps == _target &&
      plan.strict == _strict &&
      (_target == null || (plan.sets == _sets && plan.restS == _rest));

  FrameSource _source() =>
      widget.camera?.call() ??
      CameraSource(
        thresholds: widget.thresholds,
        front: _settings.frontCamera,
        onLens: (front) async {
          // Remembered for the next screen (and the next step of a circuit).
          _settings = _settings.copyWith(frontCamera: front);
          await _settingsStore.save(_settings);
        },
      );

  Voice _voice() => widget.camera == null
      ? SystemVoice(rate: _settings.speechRate)
      : const SilentVoice();

  @override
  Widget build(BuildContext context) {
    _loadDefaults();
    void open(Widget screen) =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => screen))
            .then((_) => _reloadHistory());
    final auto = _exercise == 'auto';
    final suggestion = auto
        ? null
        : suggest(_past, _exercise, widget.thresholds);
    final targets = {5, 8, 10, 12, 15, 20, ?_target}.toList()..sort();
    final last = _past.isEmpty ? null : _past.last;
    final text = Theme.of(context).textTheme;
    void start() => open(
      SessionScreen(
        thresholds: widget.thresholds,
        exercise: _exercise,
        view: _view,
        source: _source(),
        voice: _voice(),
        history: widget.history,
        model: widget.model,
        settings: _settings,
        plan: WorkoutPlan(
          strict: _strict,
          targetReps: _target,
          sets: _target == null ? 1 : _sets,
          restS: _rest,
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'PoseCoach',
          style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.5),
        ),
        actions: [
          IconButton(
            tooltip: 'Réglages',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => Navigator.of(context)
                .push(
                  MaterialPageRoute<void>(
                    builder: (_) => SettingsScreen(
                      thresholds: widget.thresholds,
                      store: _settingsStore,
                      contacts: widget.contacts,
                    ),
                  ),
                )
                .then((_) => _reloadSettings()),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          if (!_settings.onboarded && widget.settings != null) ...[
            StudioCard(
              tone: StudioTone.success,
              onTap: _openGuide,
              child: const Row(
                children: [
                  Icon(Icons.phone_iphone_rounded, color: Studio.accent),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Nouveau ? Pose ton iPhone en 3 étapes '
                      '(hauteur, 3 m, profil).',
                    ),
                  ),
                  Icon(Icons.chevron_right),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          DashboardHeader(
            dashboard: Dashboard.of(_past, DateTime.now()),
            weeklyGoal: _settings.weeklyReps,
            onOpen: switch (widget.history) {
              final store? => () => open(
                HistoryScreen(
                  store: store,
                  thresholds: widget.thresholds,
                  exportCsv: widget.exportCsv,
                ),
              ),
              null => null,
            },
          ),
          const SizedBox(height: 12),
          Card(
            color: Studio.surfaceHigh,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Prêt à t’entraîner ?',
                    style: text.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    last == null
                        ? 'Pose le téléphone, recule, et laisse-toi guider.'
                        : 'Dernière séance : ${exerciseLabels[last.exercise] ?? last.exercise}, '
                              '${last.counted} répétitions.',
                    style: const TextStyle(color: Studio.muted),
                  ),
                  const SizedBox(height: 16),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      for (final e in exerciseLabels.entries)
                        ButtonSegment(value: e.key, label: Text(e.value)),
                      if (widget.model != null)
                        const ButtonSegment(
                          value: 'auto',
                          icon: Icon(Icons.auto_awesome, size: 18),
                          label: Text('Auto'),
                        ),
                    ],
                    selected: {_exercise},
                    onSelectionChanged: (s) =>
                        setState(() => _exercise = s.first),
                  ),
                  if (auto)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Détection auto : l’app reconnaît squat, dips ou jump squat '
                        'et compte dès le début'
                        '${widget.model?.status.startsWith('synthetic') ?? false ? ' (prototype)' : ''}.',
                        style: const TextStyle(color: Studio.muted),
                      ),
                    ),
                  if (!auto) ...[
                    const SizedBox(height: 16),
                    ExercisePreview(
                      exercise: _exercise,
                      thresholds: widget.thresholds,
                      objective: _target == null
                          ? 'Objectif : série libre'
                          : 'Objectif : $_sets × $_target'
                                '${_strict ? ' (strict)' : ''}',
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: start,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Commencer la séance'),
                  ),
                ],
              ),
            ),
          ),
          if (suggestion != null)
            Card(
              child: ListTile(
                leading: const Icon(Icons.trending_up, color: Studio.accent),
                title: Text('Suggestion : ${suggestion.targetReps} par série'),
                subtitle: Text(suggestion.reason),
                trailing: TextButton(
                  onPressed: suggestion.targetReps == _target
                      ? null
                      : () => setState(() => _target = suggestion.targetReps),
                  child: const Text('Utiliser'),
                ),
              ),
            ),
          const SizedBox(height: 12),
          Text('Réglages de la séance', style: text.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in Preset.all(widget.thresholds.data))
                ChoiceChip(
                  label: Text(preset.name),
                  selected: _matches(preset.plan),
                  onSelected: (_) => setState(() {
                    _target = preset.plan.targetReps;
                    _sets = preset.plan.sets;
                    _rest = preset.plan.restS;
                    _strict = preset.plan.strict;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'profil', label: Text('De profil')),
              ButtonSegment(value: 'face', label: Text('De face')),
            ],
            selected: {_view},
            onSelectionChanged: (s) => setState(() => _view = s.first),
          ),
          const SizedBox(height: 8),
          _choice<int?>('Répétitions par série', _target, [
            (null, 'Libre'),
            for (final n in targets) (n, '$n'),
          ], (v) => _target = v),
          if (_target != null) ...[
            _choice<int>('Séries', _sets, [
              for (final n in const [1, 2, 3, 4, 5]) (n, '$n'),
            ], (v) => _sets = v),
            if (_sets > 1)
              _choice<int>('Repos', _rest, [
                for (final n in const [30, 60, 90, 120, 180]) (n, '$n s'),
              ], (v) => _rest = v),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Mode strict'),
            subtitle: const Text(
              'Seules les répétitions sans conseil de posture comptent',
            ),
            value: _strict,
            onChanged: (v) => setState(() => _strict = v),
          ),
          const SizedBox(height: 16),
          Text('Accès rapide', style: text.titleMedium),
          const SizedBox(height: 8),
          _Tile(
            icon: Icons.play_circle_outline,
            label: 'Voir la démonstration',
            onTap: () => open(
              DemoScreen(
                exercise: auto ? 'squat' : _exercise,
                thresholds: widget.thresholds,
              ),
            ),
          ),
          _Tile(
            icon: Icons.route_rounded,
            label: 'Circuits guidés',
            onTap: () {
              void run(Circuit circuit) => open(
                CircuitScreen(
                  circuit: circuit,
                  thresholds: widget.thresholds,
                  source: _source,
                  voice: _voice(),
                  history: widget.history,
                  settings: _settings,
                ),
              );
              open(
                CircuitPickerScreen(
                  thresholds: widget.thresholds,
                  open: run,
                  onCustom: () => open(
                    CustomCircuitBuilder(
                      thresholds: widget.thresholds,
                      store: widget.circuits,
                      onStart: run,
                    ),
                  ),
                ),
              );
            },
          ),
          _Tile(
            icon: Icons.shield_outlined,
            label: 'Surveillance (chutes)',
            onTap: () => open(
              SurveillanceScreen(
                thresholds: widget.thresholds,
                source: _source(),
                contacts: widget.contacts,
                voice: _voice(),
              ),
            ),
          ),
          for (final test in PerformanceTest.values)
            _Tile(
              icon: Icons.timer_outlined,
              label: performanceTestLabels[test]!,
              onTap: () => open(
                PerformanceTestScreen(
                  test: test,
                  thresholds: widget.thresholds,
                  source: _source(),
                  voice: _voice(),
                  results: widget.tests,
                ),
              ),
            ),
          if (widget.tests case final tests?)
            _Tile(
              icon: Icons.trending_up_rounded,
              label: 'Suivi des tests',
              onTap: () => open(
                TestProgressScreen(store: tests, thresholds: widget.thresholds),
              ),
            ),
          if (widget.history case final store?)
            _Tile(
              icon: Icons.insights_outlined,
              label: 'Historique et progression',
              onTap: () => open(
                HistoryScreen(
                  store: store,
                  thresholds: widget.thresholds,
                  exportCsv: widget.exportCsv,
                ),
              ),
            ),
          if (widget.jury case final jury?)
            _Tile(
              icon: Icons.slideshow_outlined,
              label: 'Mode démo (jury)',
              onTap: () => open(jury()),
            ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () => open(const LabScreen()),
            child: const Text('Labo (enregistrer des données)'),
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.symmetric(vertical: 4),
    child: ListTile(
      minTileHeight: 56,
      leading: Icon(icon, color: Studio.accent),
      title: Text(label),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );
}
