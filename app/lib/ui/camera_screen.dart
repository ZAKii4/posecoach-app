/// What every screen with a live camera shares: starting it, saying clearly why it does not
/// work, turning it towards the person, and following the phone in landscape.
library;

import 'package:material_ui/material_ui.dart';

import '../camera/camera_problem.dart';
import '../platform/phone.dart';
import '../session/frame_source.dart';
import 'orientation_scope.dart';
import 'studio_widgets.dart';
import 'theme.dart';

mixin CameraScreen<T extends StatefulWidget> on State<T> {
  FrameSource get cameraSource;

  CameraProblem? cameraIssue;
  bool _switching = false;
  bool? _landscape;
  final _orientation = OrientationScope();

  bool get cameraMirrored => isMirrored(cameraSource);

  void startCamera() {
    cameraSource.start().catchError(reportCameraError);
  }

  void reportCameraError(Object error) {
    if (mounted) setState(() => cameraIssue = cameraProblem(error));
  }

  Future<void> switchCamera() async {
    final source = cameraSource;
    if (source is! LiveCamera || _switching) return;
    setState(() => _switching = true);
    try {
      await source.switchLens();
      cameraIssue = null;
    } on Object catch (e) {
      cameraIssue = cameraProblem(e);
    }
    if (mounted) setState(() => _switching = false);
  }

  /// From now on the screen keeps its orientation (the images keep one size).
  void lockOrientation() => _orientation.lock(landscape: _landscape ?? false);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    if (landscape == _landscape) return;
    _landscape = landscape;
    final source = cameraSource;
    if (source is LiveCamera) {
      source.setLandscape(landscape).catchError(reportCameraError);
    }
  }

  @override
  void dispose() {
    _orientation.release();
    super.dispose();
  }

  /// Front <-> back; null when the images do not come from a camera (replay).
  Widget? flipButton() {
    if (cameraSource is! LiveCamera) return null;
    return IconButton(
      tooltip: cameraMirrored
          ? 'Passer à la caméra arrière'
          : 'Passer à la caméra avant (miroir)',
      onPressed: _switching ? null : switchCamera,
      icon: const Icon(Icons.flip_camera_ios_rounded),
    );
  }

  /// Covers the picture while the camera does not work.
  Widget cameraIssuePanel(CameraProblem issue) => CameraIssuePanel(
    issue: issue,
    onRetry: () {
      setState(() => cameraIssue = null);
      startCamera();
    },
  );
}

class CameraIssuePanel extends StatelessWidget {
  const CameraIssuePanel({
    super.key,
    required this.issue,
    required this.onRetry,
    this.onSettings = openPhoneSettings,
  });

  final CameraProblem issue;
  final VoidCallback onRetry;
  final Future<bool> Function() onSettings;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: StudioCard(
        tone: StudioTone.warn,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.no_photography_rounded,
              size: 48,
              color: Studio.warn,
            ),
            const SizedBox(height: 12),
            Text(
              issue.title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              issue.advice,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Studio.muted),
            ),
            const SizedBox(height: 16),
            if (issue.openSettings)
              FilledButton.icon(
                onPressed: onSettings,
                icon: const Icon(Icons.settings_rounded),
                label: const Text('Ouvrir Réglages'),
              )
            else
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Réessayer'),
              ),
          ],
        ),
      ),
    ),
  );
}
