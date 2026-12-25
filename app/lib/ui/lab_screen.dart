import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../camera/camera_problem.dart';
import '../camera/pose_camera.dart';
import '../core/countdown.dart';
import '../core/fps_meter.dart';
import '../core/model.dart';
import '../core/recording.dart';
import '../core/thresholds.dart';
import '../platform/keep_awake.dart';
import '../session/take_quality.dart';
import '../platform/voice.dart';
import '../session/frame_source.dart';
import 'camera_screen.dart';
import 'session_screen.dart';
import 'skeleton_painter.dart';
import 'studio_widgets.dart';
import 'take_card.dart';
import 'theme.dart';

/// Choice "no scripted fault": the volunteer performs the movement correctly.
const noFault = 'faute : aucune';

/// Seconds between pressing "Enregistrer" and the first recorded image.
const _countdownSeconds = 5;

/// Lab screen: live skeleton, measured rate and CSV recording.
class LabScreen extends StatefulWidget {
  const LabScreen({super.key});

  @override
  State<LabScreen> createState() => _LabScreenState();
}

class _LabScreenState extends State<LabScreen> with WidgetsBindingObserver {
  final _camera = PoseCamera();
  final _imageRate = FpsMeter();
  final _poseRate = FpsMeter();
  final _subject = TextEditingController(text: 's01');
  final _expectedReps = TextEditingController();

  Thresholds? _thresholds;
  PoseSample? _sample;
  double? _imageFps, _poseFps;
  List<PoseFrame>? _recorded; // non-null while recording
  String _exercise = 'squat';
  String _view = 'profil';
  String _fault = noFault;
  bool _consent = false;
  String? _message;
  CameraProblem? _issue;
  Countdown? _countdown;
  Timer? _timer;

  /// Pseudonym the consent was given for: renaming withdraws it.
  String _consentedFor = '';

  /// Analysed images without a person during the take (for the complete-skeleton share).
  int _missed = 0;
  TakeDiagnostic? _diagnostic;

  /// The last take, kept in memory to replay it in the coach.
  ({List<PoseFrame> frames, String exercise, String view})? _lastTake;

  /// Takes already saved today, per exercise (from the file names).
  Map<String, int> _today = const {};

  Future<void> _refreshTakes() async {
    try {
      final folder = await getApplicationDocumentsDirectory();
      final names = [
        await for (final f in folder.list()) f.uri.pathSegments.last,
      ];
      final today = takesOn(names, DateTime.now());
      if (mounted) setState(() => _today = today);
    } on Object {
      // Listing failed: the counter is simply not shown.
    }
  }

  /// Share of complete skeletons over the last seconds, while recording.
  LiveCompleteness? _live;
  double? _liveShare;
  String? _takeName;

  @override
  void initState() {
    super.initState();
    keepAwake(true);
    WidgetsBinding.instance.addObserver(this);
    _subject.addListener(() {
      final next = consentAfterEdit(
        consent: _consent,
        consentedFor: _consentedFor,
        pseudonym: _subject.text,
      );
      if (next != _consent) setState(() => _consent = next);
    });
    _start();
  }

  /// Leaving the app during a take saves what was recorded, atomically, before iOS may
  /// suspend or kill the app. Not on `inactive`: a glance at the Control Center or an
  /// incoming notification banner must not cut the take.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (leavesForeground(state) && _recorded != null) {
      _stopRecording(emergency: true);
    }
  }

  /// Front <-> back, between two takes.
  Future<void> _flip() async {
    try {
      await _camera.switchLens();
    } on Object catch (error) {
      _onError(error);
    }
    if (mounted) setState(() {});
  }

  Future<void> _start() async {
    try {
      final thresholds = await Thresholds.load();
      await _camera.start(onSample: _onSample, onError: _onError);
      if (mounted) setState(() => _thresholds = thresholds);
      await _refreshTakes();
    } catch (error) {
      _onError(error);
    }
  }

  void _onSample(PoseSample sample) {
    if (!mounted) return;
    final frame = sample.frame;
    if (frame != null) {
      _recorded?.add(frame);
    } else if (_recorded != null) {
      _missed++;
    }
    if (_recorded != null && _thresholds != null) {
      _live ??= LiveCompleteness(_thresholds!);
      _liveShare = _live!.add(sample.t, frame);
    }
    setState(() {
      _sample = sample;
      _imageFps = _imageRate.tick(sample.t) ?? _imageFps;
      if (frame != null) _poseFps = _poseRate.tick(sample.t) ?? _poseFps;
    });
  }

  void _onError(Object error) {
    if (mounted) setState(() => _issue = cameraProblem(error));
  }

  /// Checks the form, then waits [_countdownSeconds] so the person can get in place.
  void _startRecording() {
    if (!_consent || !isPseudonym(_subject.text)) {
      setState(
        () => _message = 'Il faut un pseudonyme (s01) et le consentement.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    final countdown = Countdown(_countdownSeconds);
    setState(() {
      _countdown = countdown;
      _message = null;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (countdown.tick()) {
        timer.cancel();
        if (mounted) {
          setState(() {
            _countdown = null;
            _recorded = [];
            _missed = 0;
            _live?.reset();
            _liveShare = null;
            _diagnostic = null;
          });
        }
      } else if (mounted) {
        setState(() {});
      }
    });
  }

  void _cancelCountdown() {
    _timer?.cancel();
    setState(() => _countdown = null);
  }

  Future<void> _stopRecording({bool emergency = false}) async {
    final frames = _recorded;
    if (frames == null) return;
    setState(() => _recorded = null);
    if (frames.length < 2) {
      setState(() => _message = 'Prise trop courte : rien n’a été enregistré.');
      return;
    }
    try {
      final context = RecordingContext(
        subject: _subject.text,
        exercise: _exercise,
        view: _view,
        source: 'mlkit',
        device: 'iPhone',
        consent: _consent,
        expectedReps: int.tryParse(_expectedReps.text),
        scriptedFault: _fault == noFault ? null : _fault,
        cameraLens: _camera.front ? 'front' : 'back',
      );
      final encoded = encodeRecording(frames, context);
      final folder = (await getApplicationDocumentsDirectory()).path;
      final name = recordingName(
        DateTime.now(),
        context,
        exists: (name) => File('$folder/$name.csv').existsSync(),
      );
      // The CSV first, then its JSON: a take without context is easy to spot and redo.
      await writeAtomically(File('$folder/$name.csv'), encoded.csv);
      await writeAtomically(File('$folder/$name.json'), encoded.json);
      await _refreshTakes();
      final thresholds = _thresholds;
      if (!mounted) return;
      setState(() {
        _takeName = '$name.csv${emergency ? ' (sauvegarde d’urgence)' : ''}';
        _lastTake = (frames: frames, exercise: _exercise, view: _view);
        _message = null;
        _diagnostic = thresholds == null
            ? null
            : diagnoseTake(
                frames,
                thresholds,
                exercise: _exercise,
                view: _view,
                missed: _missed,
                expectedReps: int.tryParse(_expectedReps.text),
              );
        if (_diagnostic == null) _message = _takeName;
      });
    } catch (error) {
      if (mounted) setState(() => _message = 'Prise non enregistrée : $error');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    keepAwake(false);
    _timer?.cancel();
    _camera.close();
    _subject.dispose();
    _expectedReps.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _camera.controller;
    final thresholds = _thresholds;
    return Scaffold(
      appBar: AppBar(
        title: const Text('PoseCoach — Labo'),
        actions: [
          IconButton(
            tooltip: _camera.front
                ? 'Passer à la caméra arrière'
                : 'Passer à la caméra avant (miroir)',
            onPressed: _recorded != null || _countdown != null ? null : _flip,
            icon: const Icon(Icons.flip_camera_ios_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: _issue != null
                    ? CameraIssuePanel(
                        issue: _issue!,
                        onRetry: () {
                          setState(() => _issue = null);
                          _start();
                        },
                      )
                    : controller == null || thresholds == null
                    ? const CircularProgressIndicator()
                    : CameraPreview(
                        controller,
                        child: CustomPaint(
                          painter: SkeletonPainter(
                            _sample?.frame,
                            thresholds.visibilityMin,
                            mirror: _camera.front,
                          ),
                        ),
                      ),
              ),
            ),
            Text(_status()),
            if (_today.isNotEmpty)
              Text(
                'Aujourd’hui : ${[for (final e in _today.entries) '${e.key} ${e.value}'].join(' · ')}',
                style: const TextStyle(color: Studio.muted, fontSize: 12),
              ),
            if (_recorded != null && _liveShare != null && thresholds != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: _liveChip(_liveShare!, thresholds),
              ),
            if (_message != null)
              Padding(padding: const EdgeInsets.all(8), child: Text(_message!)),
            if (_diagnostic case final d? when _recorded == null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: TakeDiagnosticCard(
                  diagnostic: d,
                  name: _takeName,
                  onReplay: _replayable ? _replay : null,
                ),
              ),
            _recordingControls(),
          ],
        ),
      ),
    );
  }

  bool get _replayable =>
      _lastTake != null &&
      _thresholds != null &&
      coachedExercises.contains(_lastTake!.exercise);

  /// The take as the coach would have seen it live: count, cues, bilan.
  void _replay() {
    final take = _lastTake!;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SessionScreen(
          thresholds: _thresholds!,
          exercise: take.exercise,
          view: take.view,
          source: ReplaySource(take.frames),
          voice: const SilentVoice(),
        ),
      ),
    );
  }

  Widget _liveChip(double share, Thresholds t) {
    final ok = share >= 1 - t.value('form', 'max_invisible_ratio');
    final window = t.value('lab', 'live_window_s').round();
    return HudPill(
      text: 'Squelette complet ${(100 * share).round()} % ($window s)',
      icon: ok ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
      colour: ok ? Studio.good : Studio.warn,
    );
  }

  String _status() {
    final sample = _sample;
    if (sample == null) return 'En attente de la caméra';
    String rate(double? value) => value?.toStringAsFixed(1) ?? '…';
    return 'pose ${rate(_poseFps)} img/s · analysées ${rate(_imageFps)} img/s\n'
        'ML Kit ${(sample.inferenceMicros / 1000).toStringAsFixed(0)} ms · '
        '${sample.width}×${sample.height}'
        '${sample.frame == null ? ' · personne non détectée' : ''}';
  }

  Widget _recordingControls() {
    final counting = _countdown != null;
    final recording = _recorded != null || counting;
    DropdownButton<String> choice(
      String value,
      List<String> items,
      ValueChanged<String> onChanged,
    ) => DropdownButton<String>(
      value: value,
      items: [
        for (final item in items)
          DropdownMenuItem(value: item, child: Text(item)),
      ],
      onChanged: recording ? null : (item) => setState(() => onChanged(item!)),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SizedBox(
                width: 60,
                child: TextField(controller: _subject, enabled: !recording),
              ),
              choice(_exercise, recordableExercises, (v) => _exercise = v),
              choice(_view, const ['profil', 'face'], (v) => _view = v),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SizedBox(
                width: 110,
                child: TextField(
                  controller: _expectedReps,
                  enabled: !recording,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'reps annoncées',
                  ),
                ),
              ),
              choice(_fault, const [noFault, ...errorCodes], (v) => _fault = v),
            ],
          ),
          Row(
            children: [
              Switch(
                value: _consent,
                onChanged: recording
                    ? null
                    : (v) => setState(() {
                        _consent = v;
                        _consentedFor = _subject.text;
                      }),
              ),
              const Expanded(child: Text('Consentement écrit obtenu')),
              FilledButton(
                onPressed: counting
                    ? _cancelCountdown
                    : (_recorded != null ? _stopRecording : _startRecording),
                child: Text(
                  counting
                      ? 'Annuler (${_countdown!.remaining} s)'
                      : (_recorded != null ? 'Arrêter' : 'Enregistrer'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
