/// Replays a recorded skeleton as if it came from the camera (tests, demo, offline analysis).
/// Mirror of the checks in `lab/posecoach/recording.py`.
library;

import '../core/model.dart';

import 'dart:async';

/// Parses the CSV written by `encodeRecording`. Throws [FormatException] on a truncated row,
/// a non-finite value, a time that does not increase or an unexpected header.
List<PoseFrame> decodeRecording(
  String csv, {
  required int width,
  required int height,
}) {
  final lines = csv
      .split('\n')
      .where((line) => line.trim().isNotEmpty)
      .toList();
  final expectedHeader = [
    't',
    for (var i = 0; i < landmarkCount; i++)
      for (final axis in const ['x', 'y', 'z', 'v']) '$axis$i',
  ];
  if (lines.isEmpty || lines.first.trim() != expectedHeader.join(',')) {
    throw const FormatException('unexpected CSV columns');
  }
  final frames = <PoseFrame>[];
  for (var n = 1; n < lines.length; n++) {
    final cells = lines[n].trim().split(',');
    if (cells.length != expectedHeader.length) {
      throw FormatException('line ${n + 1}: ${cells.length} columns');
    }
    final t = int.parse(cells[0]);
    if (frames.isNotEmpty && t <= frames.last.t) {
      throw FormatException('line ${n + 1}: time does not increase');
    }
    final values = [for (final c in cells.skip(1)) double.parse(c)];
    if (!values.every((v) => v.isFinite)) {
      throw FormatException('line ${n + 1}: non-finite value');
    }
    frames.add(
      PoseFrame(
        t,
        [
          for (var i = 0; i < landmarkCount; i++)
            Landmark(
              values[4 * i],
              values[4 * i + 1],
              values[4 * i + 2],
              values[4 * i + 3],
            ),
        ],
        width,
        height,
      ),
    );
  }
  return frames;
}

/// Emits the frames at their original pace divided by [speed] (use a large speed in tests).
Stream<PoseFrame> replay(List<PoseFrame> frames, {double speed = 1}) async* {
  for (var i = 0; i < frames.length; i++) {
    if (i > 0) {
      final gap = frames[i].t - frames[i - 1].t;
      await Future<void>.delayed(Duration(microseconds: (gap / speed).round()));
    }
    yield frames[i];
  }
}
