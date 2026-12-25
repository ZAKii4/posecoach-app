import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../core/image_quality.dart';
import '../core/mirror.dart';
import '../core/model.dart';
import '../core/thresholds.dart';
import 'pose_converter.dart';

/// What happened to one analyzed camera image.
class PoseSample {
  const PoseSample({
    required this.t,
    required this.frame,
    required this.inferenceMicros,
    required this.width,
    required this.height,
    this.quality,
  });

  final int t;

  /// M0 / V5: brightness, sharpness and framing; null when not measured (no thresholds,
  /// replay). Present even without a person, so that "too dark" can be said.
  final FrameQuality? quality;

  /// Null when no person was detected.
  final PoseFrame? frame;
  final int inferenceMicros;
  final int width, height;
}

/// The orientation of the images for a screen held in portrait or [landscape]: which side
/// is up in landscape comes from the phone itself ([device]). When it does not say (screen
/// locked in landscape, phone tilted back), the [current] side is kept.
DeviceOrientation captureOrientation(
  bool landscape,
  DeviceOrientation device, [
  DeviceOrientation? current,
]) {
  const sides = [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ];
  if (!landscape) return DeviceOrientation.portraitUp;
  if (sides.contains(device)) return device;
  return current != null && sides.contains(current) ? current : sides.first;
}

/// Back or front camera, ML Kit fast model in stream mode.
///
/// The orientation is locked to the one of the screen, so AVFoundation delivers upright
/// buffers and ML Kit coordinates need no rotation. The buffers of the front camera are
/// mirrored: [unmirror] restores the real left and right before anything else sees them.
class PoseCamera {
  /// With [thresholds], the image quality is measured every `quality.every_n_frames` images.
  PoseCamera({this.thresholds, this.front = false});

  /// Which camera is used (or will be, at the next [start]).
  bool front;
  bool _landscape = false, _switching = false;
  void Function(PoseSample sample)? _onSample;
  void Function(Object error)? _onError;

  final Thresholds? thresholds;
  int _frames = 0;
  double? _light, _focus, _subject;
  final _detector = PoseDetector(options: PoseDetectorOptions());
  final _clock = Stopwatch();
  CameraController? _controller;
  bool _busy = false;
  bool _closed = false;

  CameraController? get controller => _controller;

  Future<void> start({
    required void Function(PoseSample sample) onSample,
    required void Function(Object error) onError,
  }) async {
    _onSample = onSample;
    _onError = onError;
    // "Réessayer": whatever is left of the previous attempt is closed first.
    await _reopen();
  }

  /// Front <-> back. The clock keeps running, so times still increase. If the other camera
  /// cannot be opened, the previous one comes back and the error is thrown.
  Future<void> switchLens() async {
    if (_switching || _closed || _onSample == null) return;
    _switching = true;
    try {
      front = !front;
      try {
        await _reopen();
      } on Object {
        front = !front;
        await _reopen();
        rethrow;
      }
    } finally {
      _switching = false;
    }
  }

  /// Opens the same camera again, after iOS took it away (app in the background).
  Future<void> restart() async {
    if (_switching || _closed || _onSample == null) return;
    _switching = true;
    try {
      await _reopen();
    } finally {
      _switching = false;
    }
  }

  Future<void> _reopen() async {
    final old = _controller;
    _controller = null;
    await old?.dispose();
    await _open();
  }

  /// Follows the screen: images stay upright in landscape too.
  Future<void> setLandscape(bool landscape) async {
    _landscape = landscape;
    await _lock();
  }

  Future<void> _lock() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final wanted = captureOrientation(
      _landscape,
      controller.value.deviceOrientation,
      controller.value.lockedCaptureOrientation,
    );
    if (controller.value.lockedCaptureOrientation == wanted) return;
    await controller.lockCaptureOrientation(wanted);
  }

  Future<void> _open() async {
    final cameras = await availableCameras();
    if (_closed) return;
    final wanted = front ? CameraLensDirection.front : CameraLensDirection.back;
    final camera = cameras.firstWhere(
      (camera) => camera.lensDirection == wanted,
      orElse: () => throw CameraException(
        front ? 'noFrontCamera' : 'noBackCamera',
        'no ${wanted.name} camera on this device',
      ),
    );
    // `medium` keeps the analyzed image near the 480 px width of the requirements.
    final controller = CameraController(
      camera,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.bgra8888,
    );
    _controller = controller;
    await controller.initialize();
    await _lock();
    // Turning the phone from one landscape side to the other changes which way is up.
    var side = controller.value.deviceOrientation;
    controller.addListener(() {
      if (controller.value.deviceOrientation == side) return;
      side = controller.value.deviceOrientation;
      if (_controller == controller) {
        _lock().catchError((Object e) => _onError?.call(e));
      }
    });
    if (_closed) return;
    _clock.start();
    await controller.startImageStream((image) async {
      // An image arriving while the previous one is processed is dropped (design, section 5).
      if (_busy || _closed || _controller != controller) return;
      _busy = true;
      try {
        final sample = await _analyze(image);
        // The camera may have been switched meanwhile.
        if (!_closed && _controller == controller) _onSample?.call(sample);
      } catch (error) {
        if (!_closed) _onError?.call(error);
      } finally {
        _busy = false;
      }
    });
  }

  Future<PoseSample> _analyze(CameraImage image) async {
    final t = _clock.elapsedMicroseconds;
    final mirrored = front;
    final plane = image.planes.single;
    final poses = await _detector.processImage(
      InputImage.fromBytes(
        bytes: plane.bytes,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: InputImageRotation.rotation0deg, // ignored on iOS
          format: InputImageFormat.bgra8888,
          bytesPerRow: plane.bytesPerRow,
        ),
      ),
    );
    var frame = poses.isEmpty
        ? null
        : poseFrameFromPose(
            poses.first,
            t: t,
            width: image.width,
            height: image.height,
          );
    final limits = thresholds;
    if (limits != null &&
        _frames++ % limits.value('quality', 'every_n_frames').toInt() == 0) {
      final gray = grayFromBgra(
        plane.bytes,
        image.width,
        image.height,
        plane.bytesPerRow,
      );
      _light = brightness(gray);
      _focus = sharpness(gray, image.width, image.height);
      _subject = frame == null
          ? null
          : subjectRatio(
              gray,
              image.width,
              image.height,
              frame.landmarks,
              limits.visibilityMin,
            );
    }
    FrameQuality? quality;
    final light = _light, focus = _focus;
    if (limits != null && light != null && focus != null) {
      quality = FrameQuality(
        light,
        focus,
        frame != null &&
            framingOk(
              frame.landmarks,
              limits.visibilityMin,
              limits.value('quality', 'framing_margin'),
            ),
        frame == null ? null : _subject,
      );
      if (frame != null) {
        frame = PoseFrame(
          t,
          frame.landmarks,
          frame.width,
          frame.height,
          quality,
        );
      }
    }
    return PoseSample(
      t: t,
      // Last step: the quality above is measured on the image as it was delivered.
      frame: frame != null && mirrored ? unmirror(frame) : frame,
      quality: quality,
      inferenceMicros: _clock.elapsedMicroseconds - t,
      width: image.width,
      height: image.height,
    );
  }

  Future<void> close() async {
    _closed = true;
    final controller = _controller;
    _controller = null;
    await controller?.dispose();
    await _detector.close();
  }
}
