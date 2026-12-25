import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../camera/pose_camera.dart';
import '../coaching/fatigue.dart';
import '../coaching/pacer.dart';
import '../coaching/voice_coach.dart';
import '../recognition/auto_exercise.dart';
import '../recognition/exercise_classifier.dart';
import '../core/gesture.dart';
import '../core/image_quality.dart';
import '../core/performance.dart';
import '../core/thresholds.dart';
import '../platform/keep_awake.dart';
import '../platform/voice.dart';
import '../session/advice.dart';
import '../session/frame_source.dart';
import '../session/history.dart';
import '../session/achievements.dart';
import '../session/settings.dart';
import '../session/spoken.dart';
import '../session/session_controller.dart';
import 'augmented_painter.dart';
import 'camera_screen.dart';
import 'overlay.dart';
import 'session_hud.dart';
import 'session_panels.dart';
import 'haptics.dart';
import 'skeleton_painter.dart';
import 'studio_widgets.dart';
import 'theme.dart';
import 'wide_layout.dart';
import 'summary_screen.dart';

export 'session_panels.dart' show sessionClock;

const exerciseLabels = {
  'squat': 'Squat',
  'dips': 'Dips',
  'jump_squat': 'Jump squat',
};

/// Live coaching: big counter, the last repetition's advice, the skeleton.
class SessionScreen extends StatefulWidget {
  const SessionScreen({
    super.key,
    required this.thresholds,
    required this.exercise,
    required this.view,
    required this.source,
    this.voice = const SilentVoice(),
    this.plan = const WorkoutPlan(),
    this.history,
    this.model,
    this.onFinished,
    this.settings = const AppSettings(),
  });

  /// Studio settings: coach verbosity, countdown, HUD side.
  final AppSettings settings;

  /// B3: needed when [exercise] is 'auto' (the exercise is recognised, then coached).
  final ExerciseModel? model;

  /// R4: called with the bilan instead of opening the summary screen (guided circuits).
  final void Function(SessionSummary summary)? onFinished;

  final Voice voice;

  /// F1: the finished session is added here (numbers of the bilan only).
  final HistoryStore? history;
  final WorkoutPlan plan;
  final Thresholds thresholds;
  final String exercise, view;
  final FrameSource source;

  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<SessionScreen>
    with WidgetsBindingObserver, CameraScreen {
  @override
  FrameSource get cameraSource => widget.source;

  SessionController? _controller;
  AutoExercise? _auto;

  /// The coached exercise: the chosen one, or the recognised one in auto mode (null before).
  String? get _exercise => _controller?.exercise;
  StreamSubscription<PoseSample>? _subscription;
  PoseSample? _sample;
  SessionUpdate? _update;
  String _feedback = 'Placez-vous, le corps entier dans l’image.';
  bool _good = true;

  /// B1: placement frame, hands-free countdown, and the ghost the user can hide.
  late final PlacementGuide _placement = PlacementGuide(
    widget.thresholds,
    countdownS: widget.settings.countdownS,
  );
  int? _spokenCountdown;

  /// M10: what the exercise and the view need from the last image; null in auto mode before
  /// the exercise is known, or without a person.
  Framing? _framing;
  late final FramingVoice _framingVoice = FramingVoice(widget.thresholds);

  /// B2: one sentence at a time, the most important first, with its own vibration.
  late final VoiceCoach _coach = VoiceCoach(widget.thresholds);
  bool _showGhost = true;

  /// R2: raising both hands above the head for `gesture.hold_s` ends the session hands-free.
  late final HandsUpDetector _handsUp = HandsUpDetector(widget.thresholds);
  double _gestureProgress = 0;

  /// R3: optional live visual tempo pacer (toggled on/off with one tap).
  late final TempoPacer _pacer = TempoPacer(widget.thresholds);
  bool _showPacer = false;
  int? _pacerStartUs;
  PacerState? _pacerState;

  /// Studio AR: bumped on each clean counted repetition, replays the green ripple.
  int _flashes = 0;

  /// F2: range and tempo of the last repetition, shown but not spoken.
  String? _detail;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    keepAwake(true);
    // Records, trophies and the score delta of the bilan compare with the sessions before.
    widget.history
        ?.load()
        .then((entries) => _previous = entries)
        .catchError((Object _) => const <HistoryEntry>[]);
    if (widget.exercise == 'auto') {
      _auto = AutoExercise(widget.thresholds, widget.model!);
      _feedback = 'Détection auto : commencez l’exercice.';
    } else {
      _controller = _newController(widget.exercise);
    }
    _subscription = widget.source.samples.listen(
      _onSample,
      onError: reportCameraError,
      onDone: _finish,
    );
    startCamera();
  }

  SessionController _newController(String exercise) => SessionController(
    widget.thresholds,
    exercise: exercise,
    view: widget.view,
    plan: widget.plan,
  );

  /// Auto mode: once the exercise is recognised, the buffered images are replayed silently so
  /// that the repetitions already done are counted.
  SessionController? _recognise(PoseSample sample) {
    final auto = _auto!;
    final found = auto.update(sample.frame, sample.t);
    if (found == null) {
      setState(() => _sample = sample);
      return null;
    }
    final controller = _newController(found);
    for (final (frame, t) in auto.buffered) {
      controller.process(frame, t);
    }
    _say('${exerciseLabels[found]} détecté.');
    _haptics.heavy();
    _feedback = '${exerciseLabels[found]} détecté : je compte.';
    return _controller = controller;
  }

  void _onSample(PoseSample sample) {
    if (!mounted) return;
    _firstT ??= sample.t;
    _lastT = sample.t;
    final gesture = _handsUp.update(sample.frame, sample.t);
    _gestureProgress = gesture.active ? gesture.progress : 0;
    if (gesture.triggered) {
      _haptics.heavy();
      _finish(); // says the short summary
      return;
    }
    if (_paused) {
      // The skeleton stays on screen; nothing is counted, judged or said.
      setState(() => _sample = sample);
      return;
    }
    final controller = _controller ?? _recognise(sample);
    if (controller == null) return;
    final update = controller.process(sample.frame, sample.t);
    if (_showPacer) {
      _pacerStartUs ??= sample.t;
      final next = _pacer.at((sample.t - _pacerStartUs!) / 1e6);
      // A light tap at each phase change: the tempo can be followed without
      // looking at the screen.
      if (_pacerState != null && next.phaseLabel != _pacerState!.phaseLabel) {
        _haptics.selection();
      }
      _pacerState = next;
    } else {
      _pacerStartUs = null;
      _pacerState = null;
    }
    _guide(sample);
    _announceSet(_update?.set, update.set);
    final rep = update.rep;
    if (update.set.index != _beadsSet) {
      _beadsSet = update.set.index;
      _beads = [];
    }
    if (rep != null) {
      _beads = [..._beads, (rep.counted, rep.score?.total)];
      final exercise = _exercise;
      final best = _previous == null || exercise == null
          ? null
          : bestCount(_previous!, exercise);
      if (!_recordBeaten &&
          rep.counted &&
          best != null &&
          update.count > best) {
        _recordBeaten = true;
        _say('Nouveau record : ${update.count} répétitions !');
        _haptics.heavy();
      }
      var tip = adviceFor(rep.errors);
      _good = rep.counted && tip == null;
      if (_good) _flashes++;
      if (widget.plan.strict && rep.counted && tip != null) {
        tip = 'Non comptée (mode strict). $tip';
      }
      _feedback = _good
          ? 'Bien ! ${update.count}${rep.jump == null ? '' : ' · ${(rep.jump!.heightM * 100).round()} cm'}${rep.quality == null ? '' : ' · régularité ${rep.quality!.score.round()}'}'
          : (tip ?? 'Répétition non comptée : allez plus loin.');
      final tempo = rep.tempo;
      _detail = tempo == null
          ? null
          : 'Amplitude ${tempo.rangeDeg.round()}° · tempo ${tempo.notation} s'
                '${rep.paths?.shoulder?.ratio == null ? '' : ' · trajet ${rep.paths!.shoulder!.ratio!.toStringAsFixed(2)}'}';
      final fatigue = rep.fatigue;
      if (fatigue != null) _velocity = fatigue;
      if (fatigue != null && fatigue.alert) {
        _good = false;
        _feedback =
            'Fatigue : ${fatigue.lossPct.round()} % de vitesse en moins. '
            'Pensez à vous arrêter.';
      }
      final verbosity = widget.settings.verbosity;
      _coach.offer([
        for (final cue in cuesForRep(
          widget.thresholds,
          rep,
          count: update.count,
          target: widget.plan.targetReps,
          setCount: update.set.count,
        ))
          if (cueAllowed(cue.kind, verbosity)) cue,
        // Coach Pro: the measured tempo of the repetition, as the lowest priority.
        if (verbosity == Verbosity.pro && rep.counted && tempo != null)
          Cue(
            CueKind.encouragement,
            'Tempo ${tempo.notation.replaceAll('-', ', ')}.'
            '${rep.score?.total == null ? '' : ' Score ${rep.score!.total!.round()}.'}',
          ),
      ], sample.t);
    }
    if (_coach.next(sample.t) case final cue?) {
      _say(cue.text);
      _vibrate(cue.haptic);
    }
    setState(() {
      _sample = sample;
      _update = update;
    });
  }

  bool _finished = false;
  List<HistoryEntry>? _previous;

  /// First and latest image times: the session clock (image time, not wall time).
  int? _firstT;
  int _lastT = 0;

  /// The session's count went past the best saved session of this exercise.
  bool _recordBeaten = false;

  /// HUD preferences: voice muted, performance column on the left (default) or right.
  bool _muted = false;

  /// Every vibration of the session; none when the setting is off.
  late final Haptics _haptics = Haptics(widget.settings.haptics);

  /// Paused: images are shown but not fed to the session (drink, adjust the phone).
  bool _paused = false;

  void _togglePause() {
    _haptics.medium();
    final paused = !_paused;
    if (paused) _say('Pause.');
    setState(() => _paused = paused);
    if (!paused) {
      // The phone or the camera may have changed meanwhile.
      _controller?.rescale();
      _say('On reprend.');
    }
  }

  /// Repetitions of the current set (counted, score) for the live beads.
  List<(bool, double?)> _beads = const [];
  int _beadsSet = 1;
  late bool _hudLeft = widget.settings.hudLeft;

  /// VBT: ascent speed of the last repetition against the best of the set.
  FatigueUpdate? _velocity;

  void _say(String text) {
    if (!_muted) widget.voice.speak(text);
  }

  /// The counting joint of the coached exercise, coloured by its progress to the target depth.
  (int, Color)? _highlight() {
    final exercise = _exercise;
    final frame = _update?.smoothFrame;
    if (exercise == null || frame == null) return null;
    final arc = jointArc(
      frame,
      exercise,
      widget.thresholds.visibilityMin,
      1,
      1,
      1,
    );
    final joint = arc?.indices?.$2;
    if (arc == null || joint == null) return null;
    final p = depthProgress(widget.thresholds, exercise, arc.degrees) ?? 0;
    return (joint, progressColor(widget.thresholds, p));
  }

  String _bestGuess(Map<String, double> p) {
    final best = p.entries.reduce((a, b) => b.value > a.value ? b : a);
    final name = best.key == 'rest'
        ? 'repos'
        : exerciseLabels[best.key] ?? best.key;
    return 'Je vois : $name (${(100 * best.value).round()} %)';
  }

  void _vibrate(Haptic haptic) {
    switch (haptic) {
      case Haptic.double:
        _haptics.heavy();
        Future<void>.delayed(const Duration(milliseconds: 150), _haptics.heavy);
      case Haptic.heavy:
        _haptics.heavy();
      case Haptic.medium:
        _haptics.medium();
      case Haptic.light:
        _haptics.light();
    }
  }

  /// B1: speaks the countdown once the whole body has stayed in the frame.
  void _guide(PoseSample sample) {
    final before = _placement.phase;
    final frame = sample.frame, exercise = _exercise;
    _framing = frame == null || exercise == null
        ? null
        : framingFor(frame.landmarks, exercise, widget.view, widget.thresholds);
    final phase = _placement.update(frame, sample.t, framing: _framing);
    if (_framingVoice.update(
          phase == PlacementPhase.searching ? framingAdvice(_framing) : null,
          sample.t,
        )
        case final advice?) {
      _say(advice);
    }
    final n = _placement.remaining;
    if (phase == PlacementPhase.countdown && n != _spokenCountdown) {
      _spokenCountdown = n;
      _say('$n');
      _haptics.selection();
    } else if (phase == PlacementPhase.go && before != PlacementPhase.go) {
      _say('C’est parti !');
      _haptics.heavy();
      _feedback = 'C’est parti !';
      lockOrientation();
      _controller?.rescale();
    } else if (phase == PlacementPhase.searching) {
      _spokenCountdown = null;
    }
  }

  /// F4: says when a set ends, when the rest is over, and ends the workout after the last set.
  void _announceSet(SetStatus? before, SetStatus now) {
    if (before == null) return;
    if (now.done && !before.done) {
      _say('Séance terminée. Bravo !');
      Future<void>.delayed(const Duration(seconds: 2), _finish);
    } else if (now.restRemainingS != null && before.restRemainingS == null) {
      _say(
        'Série ${before.index} terminée. Repos ${widget.plan.restS} secondes.',
      );
      _haptics.heavy();
    } else if (now.index > before.index) {
      _say('Série ${now.index}. C’est reparti !');
      _haptics.heavy();
    }
  }

  /// Ends the session: navigate first, `dispose` stops the camera and the subscription.
  void _finish() {
    if (!mounted || _finished) return;
    _finished = true;
    final controller = _controller;
    if (controller == null) {
      Navigator.of(context).pop();
      return;
    }
    final summary = controller.summary();
    // A circuit announces its own transitions.
    if (widget.onFinished == null) _say(spokenSummary(summary));
    final store = widget.history;
    if (store != null && worthKeeping(summary)) {
      // Fire and forget: a failed write must not block the bilan.
      store
          .add(HistoryEntry.of(summary, DateTime.now(), widget.view))
          .catchError((Object _) {});
    }
    if (widget.onFinished case final done?) {
      done(summary);
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => SummaryScreen(
          summary: summary,
          review: controller.review(),
          thresholds: widget.thresholds,
          trace: controller.trace,
          reps: controller.reps,
          previous: _previous,
        ),
      ),
    );
  }

  /// The camera is suspended when the app leaves the screen: end the session cleanly
  /// (bilan of what was counted) instead of resuming on a frozen preview (M22).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _finish();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    keepAwake(false);
    // Finished normally: let the closing summary play over the bilan.
    if (!_finished) widget.voice.stop();
    _subscription?.cancel();
    widget.source.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bigText = MediaQuery.textScalerOf(context).scale(10) >= 14;
    final update = _update;
    final rest = update?.set.restRemainingS;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _stage(update, bigText),
          if (rest != null && update != null)
            Positioned.fill(
              child: RestOverlay(
                remainingS: rest,
                totalS: widget.plan.restS,
                finishedSet: update.set.index,
                finishedCount: update.set.completed.isEmpty
                    ? 0
                    : update.set.completed.last,
                nextSet: update.set.index + 1,
                sets: widget.plan.sets,
                target: widget.plan.targetReps,
                onSkip: () {
                  _haptics.medium();
                  _controller?.skipRest(_sample?.t ?? 0);
                },
                extendS: widget.thresholds
                    .value('settings', 'rest_extend_s')
                    .round(),
                onExtend: () {
                  _haptics.selection();
                  _controller?.extendRest(
                    widget.thresholds
                        .value('settings', 'rest_extend_s')
                        .round(),
                  );
                },
              ),
            ),
          if (_paused)
            Positioned.fill(child: PauseOverlay(onResume: _togglePause)),
        ],
      ),
    );
  }

  /// The picture above the dock (never under it: the feet stay visible), the top bar and
  /// the performance HUD over the picture.
  Widget _stage(SessionUpdate? update, bool bigText) => isLandscape(context)
      ? _wideStage(update, bigText)
      : Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Align(
                    alignment: Alignment.bottomCenter,
                    // Points estimated outside the image are not drawn over the panels.
                    child: cameraIssue == null
                        ? ClipRect(child: _picture())
                        : cameraIssuePanel(cameraIssue!),
                  ),
                  SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          // Accessibility text sizes: top bar and dock scroll rather than
                          // pushing the buttons off the screen.
                          if (bigText)
                            Flexible(
                              child: SingleChildScrollView(
                                child: _topBar(update),
                              ),
                            )
                          else
                            _topBar(update),
                          const SizedBox(height: 8),
                          Expanded(
                            // Upper corner, at most 38 % of the width: the body (centred,
                            // whole) stays visible beside it.
                            child: Align(
                              alignment: _hudLeft
                                  ? Alignment.topLeft
                                  : Alignment.topRight,
                              child: FractionallySizedBox(
                                widthFactor: 0.38,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: _hudLeft
                                      ? Alignment.topLeft
                                      : Alignment.topRight,
                                  child: cameraIssue == null
                                      ? _performanceHud(update)
                                      : const SizedBox.shrink(),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (bigText)
              Flexible(child: SingleChildScrollView(child: _dockArea(update)))
            else
              _dockArea(update),
          ],
        );

  /// Landscape: toggles and picture on one side; count, cue and actions on the other.
  Widget _wideStage(SessionUpdate? update, bool bigText) => SafeArea(
    child: SplitView(
      panelOnLeft: _hudLeft,
      picture: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(spacing: 8, children: [?_flip(), ..._toggles()]),
          ),
          Expanded(
            child: Center(
              child: cameraIssue == null
                  ? ClipRect(child: _picture())
                  : cameraIssuePanel(cameraIssue!),
            ),
          ),
        ],
      ),
      panel: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Column(
          children: [
            if (!bigText) ...[_pills(update), const SizedBox(height: 8)],
            // The count takes what the cue leaves, at least 45 %: a long cue scrolls.
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => Column(
                  children: [
                    Expanded(
                      child: cameraIssue == null
                          ? SizedBox.expand(
                              child: _performanceHud(update, wide: true),
                            )
                          : const SizedBox.shrink(),
                    ),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: box.maxHeight * 0.55 - 8,
                      ),
                      child: SingleChildScrollView(child: _cueCard(update)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            _actions(update),
          ],
        ),
      ),
    ),
  );

  /// Not during a set: the picture would be cut for a second.
  Widget? _flip() =>
      _placement.phase != PlacementPhase.go || _paused ? flipButton() : null;

  Widget _dockArea(SessionUpdate? update) => SafeArea(
    top: false,
    child: Padding(padding: const EdgeInsets.all(12), child: _dock(update)),
  );

  /// The camera (or replay) with the skeleton and the augmented layer. Loose constraints
  /// only: tight ones would stretch the picture and its angles.
  Widget _picture() => widget.source.preview(
    TweenAnimationBuilder<double>(
      key: ValueKey(_flashes),
      tween: Tween(begin: _flashes == 0 ? 1 : 0, end: 1),
      duration: const Duration(milliseconds: 650),
      builder: (context, flash, child) => CustomPaint(
        painter: SkeletonPainter(
          _sample?.frame,
          widget.thresholds.visibilityMin,
          ghost: _showGhost ? _update?.ghost : null,
          trail: _update?.trail,
          highlight: _highlight(),
          mirror: cameraMirrored,
          flash: flash,
        ),
        foregroundPainter: AugmentedPainter(
          thresholds: widget.thresholds,
          exercise: _exercise ?? widget.exercise,
          update: _update,
          placement: _placement.phase,
          countdown: _placement.remaining,
          gestureProgress: _gestureProgress,
          pacer: _pacerState,
          railOnLeft: !_hudLeft,
          edges: missingEdges(_framing),
          mirror: cameraMirrored,
        ),
      ),
    ),
  );

  /// Top HUD: exercise and view, image rate and light, quick toggles.
  Widget _topBar(SessionUpdate? update) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          // The pills share what the camera button leaves: the exercise stays readable.
          Expanded(child: _pills(update)),
          ?_flip(),
        ],
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: _toggles()),
    ],
  );

  Widget _pills(SessionUpdate? update) {
    final title = _exercise == null
        ? 'Détection auto'
        : '${exerciseLabels[_exercise] ?? _exercise}${_auto == null ? '' : ' (auto)'}';
    final seen = update?.detectedView;
    final lightOk =
        qualityAdvice(_sample?.quality, widget.thresholds, framing: _framing) ==
        null;
    final fps = update?.fps;
    return Row(
      children: [
        Flexible(
          child: HudPill(
            icon: Icons.fitness_center_rounded,
            text:
                '$title · ${widget.view}${seen == null ? '' : ' (vu : $seen)'}',
            colour: Studio.text,
          ),
        ),
        const SizedBox(width: 8),
        HudPill(
          icon: lightOk ? Icons.wb_sunny_rounded : Icons.wb_cloudy_rounded,
          text: fps == null ? '– img/s' : '${fps.round()} img/s',
          colour: lightOk ? Studio.text : Studio.warn,
          semanticsLabel:
              'Cadence ${fps?.round() ?? 'inconnue'} images par seconde, '
              'lumière ${lightOk ? 'correcte' : 'à corriger'}',
        ),
      ],
    );
  }

  /// Pause first: always in sight, even when the row scrolls (landscape).
  List<Widget> _toggles() => [
    ActionChip(
      avatar: const Icon(Icons.pause_rounded, size: 18),
      label: const Text('Pause'),
      onPressed: _togglePause,
    ),
    Semantics(
      label: 'Afficher le fantôme',
      child: FilterChip(
        avatar: const Icon(Icons.person_outline, size: 18),
        label: const Text('Fantôme'),
        selected: _showGhost,
        onSelected: (v) => setState(() => _showGhost = v),
      ),
    ),
    Semantics(
      label: 'Guide de tempo visuel',
      child: FilterChip(
        avatar: const Icon(Icons.speed_rounded, size: 18),
        label: const Text('Tempo'),
        selected: _showPacer,
        onSelected: (v) => setState(() {
          _showPacer = v;
          if (!v) {
            _pacerStartUs = null;
            _pacerState = null;
          }
        }),
      ),
    ),
    Semantics(
      label: 'Coach vocal',
      child: FilterChip(
        avatar: Icon(
          _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
          size: 18,
        ),
        label: const Text('Voix'),
        selected: !_muted,
        onSelected: (v) => setState(() {
          _muted = !v;
          if (_muted) widget.voice.stop();
        }),
      ),
    ),
    Semantics(
      label: 'Côté du compteur',
      child: ActionChip(
        avatar: Icon(
          _hudLeft
              ? Icons.align_horizontal_left_rounded
              : Icons.align_horizontal_right_rounded,
          size: 18,
        ),
        label: Text(_hudLeft ? 'HUD gauche' : 'HUD droite'),
        onPressed: () {
          _haptics.selection();
          setState(() => _hudLeft = !_hudLeft);
        },
      ),
    ),
  ];

  Widget _performanceHud(SessionUpdate? update, {bool wide = false}) =>
      PerformanceHud(
        update: update,
        plan: widget.plan,
        view: widget.view,
        thresholds: widget.thresholds,
        velocity: _velocity,
        elapsedUs: _firstT == null ? null : _lastT - _firstT!,
        recordBeaten: _recordBeaten,
        beads: _beads,
        wide: wide,
      );

  String? _cameraAdvice(SessionUpdate? update) => update == null
      ? null
      : cameraAdvice(widget.view, update.detectedView, update.obliqueView);

  /// Bottom dock: the main cue readable at 3 m, warnings, then the actions.
  Widget _dock(SessionUpdate? update) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [_cueCard(update), const SizedBox(height: 12), _actions(update)],
  );

  Widget _cueCard(SessionUpdate? update) {
    final lost = update != null && !update.posed;
    final warnings = <String>[
      if (qualityAdvice(_sample?.quality, widget.thresholds, framing: _framing)
          case final tip?)
        tip
      else if (lost)
        'Personne non détectée : revenez dans l’image',
      if (update != null && update.performance != Performance.normal)
        'iPhone trop lent (${update.fps?.round() ?? '?'} img/s) : '
            '${update.performance == Performance.tooSlow ? 'le comptage peut se tromper' : 'conseils de posture coupés'}'
            '${widget.plan.strict ? ', mode strict suspendu' : ''}.',
      ?_cameraAdvice(update),
      if (_auto?.probabilities case final p? when _controller == null)
        _bestGuess(p),
    ];
    // During the placement the main line is what to correct, readable at 3 m.
    final placing = _placement.phase == PlacementPhase.searching
        ? framingAdvice(_framing)
        : null;
    if (placing != null) warnings.remove(placing);
    final cue = cameraIssue?.title ?? placing ?? _feedback;
    final good = cameraIssue == null && placing == null && _good;
    return CueCard(
      cue: cue,
      good: good,
      detail: cameraIssue == null ? _detail : null,
      warnings: warnings,
    );
  }

  Widget _actions(SessionUpdate? update) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      if (widget.plan.sets > 1 &&
          update != null &&
          update.set.restRemainingS == null &&
          update.set.index < widget.plan.sets) ...[
        Expanded(
          child: OutlinedButton(
            onPressed: () => _controller?.endSet(_sample?.t ?? 0),
            child: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('Série suivante'),
            ),
          ),
        ),
        const SizedBox(width: 12),
      ],
      Expanded(
        child: FilledButton.icon(
          onPressed: _finish,
          icon: const Icon(Icons.flag_rounded),
          label: const FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('Terminer'),
          ),
        ),
      ),
    ],
  );
}
