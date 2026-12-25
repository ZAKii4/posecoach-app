import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../camera/pose_camera.dart';
import '../core/image_quality.dart';
import '../core/thresholds.dart';
import '../platform/keep_awake.dart';
import '../platform/phone.dart';
import '../platform/voice.dart';
import '../session/emergency_contact.dart';
import '../session/frame_source.dart';
import '../session/surveillance_controller.dart';
import '../session/surveillance_log.dart';
import 'camera_screen.dart';
import 'fall_lab_screen.dart';
import 'skeleton_painter.dart';
import 'studio_widgets.dart';
import 'theme.dart';
import 'wide_layout.dart';

/// Fall surveillance: watches quietly, and takes over the screen when an alert fires.
class SurveillanceScreen extends StatefulWidget {
  const SurveillanceScreen({
    super.key,
    required this.thresholds,
    required this.source,
    this.contacts,
    this.dialer = const SystemDialer(),
    this.voice = const SilentVoice(),
    this.now = DateTime.now,
  });

  /// Wall clock (tests replace it): the camera's one stops with the camera.
  final DateTime Function() now;

  final Thresholds thresholds;
  final FrameSource source;

  /// F11: where the emergency number is kept (phone only); null hides the contact.
  final ContactStore? contacts;
  final Dialer dialer;
  final Voice voice;

  @override
  State<SurveillanceScreen> createState() => _SurveillanceScreenState();
}

class _SurveillanceScreenState extends State<SurveillanceScreen>
    with WidgetsBindingObserver, CameraScreen {
  @override
  FrameSource get cameraSource => widget.source;

  /// Since when the app is off the screen, and what to say about it once back.
  DateTime? _awaySince;
  String? _gap;

  late final SurveillanceController _controller;
  StreamSubscription<PoseSample>? _subscription;
  PoseSample? _sample;
  SurveillanceUpdate? _update;
  String? _error;

  /// F11: emergency number, and the countdown before its call is opened.
  String? _contact;
  final _typed = TextEditingController();
  Timer? _alarm;
  int _left = 0;
  bool _called = false;

  /// B3 Sérénité: status, confidence and the local log; a test alert never calls anyone.
  late final _log = SurveillanceLog(widget.thresholds);
  bool _testing = false;

  int get _countdown =>
      widget.thresholds.value('emergency', 'call_countdown_s').round();
  int get _voiceEvery =>
      widget.thresholds.value('emergency', 'voice_every_s').round();

  void _startAlarm() {
    _alarm?.cancel();
    _left = _countdown;
    _called = false;
    widget.voice.speak(
      _testing
          ? 'Test de l’alerte. Touchez Je vais bien.'
          : 'Chute détectée. Touchez Je vais bien si tout va bien.',
    );
    _alarm = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() => _left--);
      HapticFeedback.heavyImpact();
      if (_left > 0 && (_countdown - _left) % _voiceEvery == 0) {
        widget.voice.speak(
          _testing
              ? 'Test de l’alerte, encore $_left secondes.'
              : _contact == null
              ? 'Chute détectée. Touchez Je vais bien si tout va bien.'
              : 'Chute détectée. Appel de votre contact dans $_left secondes.',
        );
      }
      if (_left <= 0) {
        timer.cancel();
        _call();
      }
    });
  }

  void _call() {
    final number = _contact;
    if (number == null || _called || _testing) return;
    setState(() => _called = true);
    widget.dialer.call(number);
  }

  void _dismiss() {
    _alarm?.cancel();
    widget.voice.stop();
    setState(() {
      _log.add(
        WatchEvent(
          _sample?.t ?? 0,
          _testing ? WatchStatus.test : WatchStatus.watching,
          'Je vais bien',
        ),
      );
      _testing = false;
      _log.status = WatchStatus.watching; // detection starts afresh
      _controller.dismiss();
      _update = null;
    });
  }

  void _testAlert() {
    setState(() {
      _testing = true;
      _log.add(WatchEvent(_sample?.t ?? 0, WatchStatus.test, 'Test lancé'));
    });
    HapticFeedback.heavyImpact();
    _startAlarm();
  }

  Future<void> _saveContact() async {
    final number = normalizeNumber(_typed.text);
    if (_typed.text.trim().isNotEmpty && number == null) {
      setState(
        () => _error = 'Numéro non reconnu : chiffres seulement, 6 à 15.',
      );
      return;
    }
    await widget.contacts?.save(number);
    if (mounted) {
      setState(() {
        _contact = number;
        _error = null;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    widget.contacts?.load().then((n) {
      if (!mounted) return;
      setState(() => _contact = n);
      _typed.text = n ?? '';
    });
    keepAwake(true);
    WidgetsBinding.instance.addObserver(this);
    _controller = SurveillanceController(widget.thresholds);
    _subscription = widget.source.samples.listen(
      _onSample,
      onError: reportCameraError,
    );
    startCamera();
  }

  /// iOS stops the camera when the app leaves the screen (call, other app, lock): nobody is
  /// watching meanwhile. It cannot be avoided, so it is said, written and repaired.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _awaySince ??= widget.now();
      return;
    }
    final since = _awaySince;
    if (state != AppLifecycleState.resumed || since == null) return;
    _awaySince = null;
    final gap = gapText(widget.now().difference(since));
    setState(() {
      _gap = 'Interrompue pendant $gap : l’app n’était plus à l’écran.';
      _log.add(WatchEvent(_sample?.t ?? 0, WatchStatus.interrupted, gap));
    });
    if (!(_update?.alerting ?? false) && !_testing) {
      widget.voice.speak('Surveillance reprise après $gap d’interruption.');
    }
    final source = widget.source;
    if (source is LiveCamera) source.restart().catchError(reportCameraError);
  }

  void _onSample(PoseSample sample) {
    if (!mounted) return;
    final update = _controller.process(sample.frame, sample.t);
    _log.update(sample.frame, sample.t, update);
    if (_testing) {
      setState(() => _sample = sample);
      return;
    }
    if (update.alerting && !(_update?.alerting ?? false)) {
      HapticFeedback.heavyImpact();
      _reveal();
      _startAlarm();
    }
    setState(() {
      _sample = sample;
      _update = update;
    });
  }

  /// Closes whatever is open above this screen (log, explanations): "Je vais bien" must
  /// never be hidden during an alert.
  void _reveal() {
    final own = ModalRoute.of(context);
    if (own == null || own.isCurrent) return;
    Navigator.of(context).popUntil((route) => route == own);
  }

  Widget _pair(bool stacked, List<Widget> two, {bool secondShrinks = false}) =>
      stacked
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: two,
        )
      : Row(
          spacing: secondShrinks ? 0 : 12,
          children: [
            Expanded(child: two.first),
            if (secondShrinks) two.last else Expanded(child: two.last),
          ],
        );

  Widget _statusCard(double? left) {
    final status = _log.status ?? WatchStatus.watching;
    final colour = switch (status) {
      WatchStatus.watching => Studio.good,
      WatchStatus.unseen => Studio.muted,
      WatchStatus.possibleFall ||
      WatchStatus.test ||
      WatchStatus.interrupted => Studio.warn,
      WatchStatus.alert => Studio.bad,
    };
    final quality = qualityAdvice(_sample?.quality, widget.thresholds);
    final confidence = _log.confidence;
    return Card(
      margin: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.shield_rounded, color: colour, size: 40),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _error ??
                        cameraIssue?.title ??
                        (left != null
                            ? 'Chute possible : alerte dans ${left.ceil()} s'
                            : watchLabels[status]!),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${quality ?? 'Image correcte'}'
                    '${confidence == null ? '' : ' · confiance ${(100 * confidence).round()} %'}',
                    style: const TextStyle(color: Studio.muted),
                  ),
                  if (_gap case final gap?)
                    Text(gap, style: const TextStyle(color: Studio.warn)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showLog() {
    setState(() => _gap = null); // read in the log
    final start = _log.events.isEmpty ? 0 : _log.events.first.t;
    String clock(int t) {
      final s = ((t - start) / 1e6).round();
      return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    }

    showModalBottomSheet<void>(
      context: context,
      builder: (_) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Journal (sur ce téléphone seulement)',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          if (_log.events.isEmpty)
            const EmptyState(
              icon: Icons.shield_outlined,
              text:
                  'Rien à signaler pour l’instant : chaque alerte et chaque '
                  'annulation s’inscriront ici.',
            ),
          for (final e in _log.events.reversed)
            ListTile(
              dense: true,
              leading: Text(
                clock(e.t),
                style: const TextStyle(fontFeatures: Studio.tabular),
              ),
              title: Text(watchLabels[e.status]!),
              subtitle: e.note == null ? null : Text(e.note!),
            ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _alarm?.cancel();
    _typed.dispose();
    widget.voice.stop();
    keepAwake(false);
    WidgetsBinding.instance.removeObserver(this);
    _subscription?.cancel();
    widget.source.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final update = _update;
    if (_testing || (update != null && update.alerting)) {
      final message = <Widget>[
        const Icon(Icons.warning_amber_rounded, size: 96),
        Text(
          _testing ? 'Test de l’alerte' : 'Chute détectée',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        Text(
          '${_left > 0 ? _left : 0}',
          textAlign: TextAlign.center,
          style: Studio.counter,
        ),
        Text(
          _testing
              ? 'Test : personne ne sera appelé.'
              : _contact == null
              ? 'Aucun contact d’urgence enregistré.'
              : _called
              ? 'Appel proposé au $_contact.'
              : 'Appel de votre contact dans $_left s',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20),
        ),
      ];
      final actions = <Widget>[
        SizedBox(
          height: 96,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Colors.black,
            ),
            onPressed: _dismiss,
            child: const Text(
              'Je vais bien',
              style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
            ),
          ),
        ),
        if (_contact != null && !_testing) ...[
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () {
              _called = false;
              _call();
            },
            child: const Text('Appeler maintenant'),
          ),
        ],
      ];
      return Scaffold(
        backgroundColor: _testing
            ? const Color(0xFF8A5A00)
            : Colors.red.shade900,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: isLandscape(context)
                // "Je vais bien" keeps half of the screen, whatever the text size.
                ? Row(
                    spacing: 24,
                    children: [
                      Expanded(
                        child: Center(
                          child: SingleChildScrollView(
                            child: Column(children: message),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: actions,
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Spacer(),
                      ...message,
                      const Spacer(),
                      ...actions,
                    ],
                  ),
          ),
        ),
      );
    }
    final left = update?.secondsLeft;
    final picture = Center(
      child: cameraIssue != null
          ? cameraIssuePanel(cameraIssue!)
          : widget.source.preview(
              CustomPaint(
                painter: SkeletonPainter(
                  _sample?.frame,
                  widget.thresholds.visibilityMin,
                  mirror: cameraMirrored,
                ),
              ),
            ),
    );
    // The landscape panel is narrow: large texts go one under the other.
    final stacked =
        isLandscape(context) && MediaQuery.textScalerOf(context).scale(10) > 13;
    final controls = <Widget>[
      if (widget.contacts != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _pair(stacked, [
            TextField(
              controller: _typed,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Contact d’urgence (numéro, reste sur ce téléphone)',
              ),
              onSubmitted: (_) => _saveContact(),
            ),
            TextButton(
              onPressed: _saveContact,
              child: const Text('Enregistrer'),
            ),
          ], secondShrinks: true),
        ),
      _statusCard(left),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _pair(stacked, [
          OutlinedButton.icon(
            onPressed: _testAlert,
            icon: const Icon(Icons.campaign_outlined),
            label: const Text('Tester l’alerte'),
          ),
          OutlinedButton.icon(
            onPressed: _showLog,
            icon: const Icon(Icons.list_alt),
            label: Text('Journal (${_log.events.length})'),
          ),
        ]),
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Surveillance'),
        actions: [
          IconButton(
            tooltip: 'Comprendre la détection',
            icon: const Icon(Icons.school_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => FallLabScreen(thresholds: widget.thresholds),
              ),
            ),
          ),
          ?flipButton(),
        ],
      ),
      body: SafeArea(
        child: isLandscape(context)
            ? SplitView(
                picture: picture,
                panel: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(children: controls),
                  ),
                ),
              )
            : Column(
                children: [
                  Expanded(child: picture),
                  ...controls,
                  const SizedBox(height: 12),
                ],
              ),
      ),
    );
  }
}
