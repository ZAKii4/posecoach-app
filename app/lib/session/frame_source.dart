/// Where the skeletons come from: the camera on the phone, or a recorded CSV in tests and demos.
library;

import 'dart:async';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

import '../camera/pose_camera.dart';
import '../core/thresholds.dart';
import '../replay/csv_source.dart';
import '../core/model.dart';

abstract class FrameSource {
  /// One sample per analyzed image; `frame` is null when no person was found.
  Stream<PoseSample> get samples;

  Future<void> start();
  Future<void> stop();

  /// The picture under the skeleton (camera preview), or a plain background, with the
  /// proportions of the image. Give it loose constraints (a Center): tight ones stretch it.
  Widget preview(Widget skeleton);
}

/// A real camera: it can be turned towards the person (mirror) and held in landscape.
abstract class LiveCamera implements FrameSource {
  /// True for the front camera: [preview] shows a mirror image, so the skeleton (always the
  /// real one, never mirrored) must be reflected when it is drawn.
  bool get mirrored;

  Future<void> switchLens();

  /// Opens the camera again after the app came back to the screen.
  Future<void> restart();
  Future<void> setLandscape(bool landscape);
}

/// Whether the skeleton must be reflected to match the picture of [source].
bool isMirrored(FrameSource source) => source is LiveCamera && source.mirrored;

class CameraSource implements LiveCamera {
  /// [onLens] is told the camera in use after each switch, to remember the choice.
  CameraSource({Thresholds? thresholds, bool front = false, this.onLens})
    : _camera = PoseCamera(thresholds: thresholds, front: front);

  final void Function(bool front)? onLens;

  final PoseCamera _camera;
  final _controller = StreamController<PoseSample>.broadcast();

  @override
  Stream<PoseSample> get samples => _controller.stream;

  @override
  Future<void> start() =>
      _camera.start(onSample: _controller.add, onError: _controller.addError);

  @override
  bool get mirrored => _camera.front;

  @override
  Future<void> switchLens() async {
    await _camera.switchLens();
    onLens?.call(_camera.front);
  }

  @override
  Future<void> restart() => _camera.restart();

  @override
  Future<void> setLandscape(bool landscape) => _camera.setLandscape(landscape);

  @override
  Future<void> stop() async {
    await _camera.close();
    await _controller.close();
  }

  @override
  Widget preview(Widget skeleton) {
    final controller = _camera.controller;
    if (controller == null || !controller.value.isInitialized) {
      return const AspectRatio(
        aspectRatio: 3 / 4,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return CameraPreview(controller, child: skeleton);
  }
}

class ReplaySource implements FrameSource {
  ReplaySource(this.frames, {this.speed = 1});

  final List<PoseFrame> frames;
  final double speed;
  final _controller = StreamController<PoseSample>.broadcast();
  StreamSubscription<PoseFrame>? _subscription;

  @override
  Stream<PoseSample> get samples => _controller.stream;

  @override
  Future<void> start() async {
    _subscription = replay(frames, speed: speed).listen(
      (frame) => _controller.add(
        PoseSample(
          t: frame.t,
          frame: frame,
          inferenceMicros: 0,
          width: frame.width,
          height: frame.height,
        ),
      ),
      onDone: _controller.close,
    );
  }

  @override
  Future<void> stop() async {
    await _subscription?.cancel();
    if (!_controller.isClosed) await _controller.close();
  }

  @override
  Widget preview(Widget skeleton) => ColoredBox(
    color: const Color(0xFF111111),
    child: frames.isEmpty
        ? skeleton
        : AspectRatio(
            aspectRatio: frames.first.width / frames.first.height,
            child: skeleton,
          ),
  );
}
