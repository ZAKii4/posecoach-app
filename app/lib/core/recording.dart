/// Skeleton recordings (design document, 3.2). Python mirror: `lab/posecoach/recording.py`.
library;

import 'dart:convert';

import 'model.dart';

/// Pseudonyms only: names never reach a file.
final _pseudonym = RegExp(r'^s\d{2}$');

/// What can be recorded. Python mirror: `EXERCISES` in `lab/data/validate.py`.
const recordableExercises = [
  'squat',
  'dips',
  'jump_squat',
  'rest',
  'fall',
  'sit',
  'lie_down',
  'bend',
];

/// Error codes of the shooting plan. Python mirror: `ERROR_CODES` in `lab/data/annotations.py`.
const errorCodes = [
  'depth',
  'trunk',
  'knees_in',
  'rom_top',
  'rom_bottom',
  'landing_stiff',
];

/// Python mirror: `CAMERA_LENSES` in `lab/data/validate.py`.
const cameraLenses = ['back', 'front'];

class RecordingContext {
  const RecordingContext({
    required this.subject,
    required this.exercise,
    required this.view,
    required this.source,
    required this.device,
    required this.consent,
    this.expectedReps,
    this.scriptedFault,
    this.cameraLens,
  });

  /// 'back' or 'front'; the skeleton itself is never mirrored. Null: not written.
  final String? cameraLens;

  final String subject, exercise, view, source, device;
  final bool consent;

  /// Repetitions announced to the volunteer: the reference of the counting metric.
  final int? expectedReps;

  /// Fault the volunteer was asked to perform on purpose: the reference of the posture
  /// metric (a skeleton judged by eye would be a circular reference).
  final String? scriptedFault;
}

class EncodedRecording {
  const EncodedRecording(this.csv, this.json);

  final String csv, json;
}

bool isPseudonym(String subject) => _pseudonym.hasMatch(subject);

String csvHeader() => [
  't',
  for (var i = 0; i < landmarkCount; i++)
    for (final axis in const ['x', 'y', 'z', 'v']) '$axis$i',
].join(',');

String _csvRow(PoseFrame frame) => [
  frame.t,
  for (final p in frame.landmarks) ...[p.x, p.y, p.z, p.v],
].join(',');

/// Mean rate over the recording, from timestamps in microseconds.
double? measuredFps(List<PoseFrame> frames) {
  if (frames.length < 2) return null;
  final span = frames.last.t - frames.first.t;
  return span <= 0 ? null : (frames.length - 1) * 1e6 / span;
}

/// Throws [ArgumentError] rather than writing a file the lab would reject.
EncodedRecording encodeRecording(
  List<PoseFrame> frames,
  RecordingContext context,
) {
  if (!context.consent) throw ArgumentError('consent is required');
  if (!isPseudonym(context.subject)) {
    throw ArgumentError('subject must be a pseudonym like s01');
  }
  if (!recordableExercises.contains(context.exercise)) {
    throw ArgumentError('unknown exercise: ${context.exercise}');
  }
  final expected = context.expectedReps;
  if (expected != null && expected < 0) {
    throw ArgumentError('expectedReps must not be negative');
  }
  final fault = context.scriptedFault;
  if (fault != null && !errorCodes.contains(fault)) {
    throw ArgumentError('unknown scripted fault: $fault');
  }
  final lens = context.cameraLens;
  if (lens != null && !cameraLenses.contains(lens)) {
    throw ArgumentError('unknown camera lens: $lens');
  }
  if (frames.length < 2) {
    throw ArgumentError('a recording needs at least two frames');
  }
  final first = frames.first;
  for (var i = 0; i < frames.length; i++) {
    final frame = frames[i];
    if (frame.landmarks.length != landmarkCount) {
      throw ArgumentError('frame $i does not have $landmarkCount landmarks');
    }
    if (frame.width != first.width || frame.height != first.height) {
      throw ArgumentError('image size changes at frame $i');
    }
    final finite = frame.landmarks.every(
      (p) => p.x.isFinite && p.y.isFinite && p.z.isFinite && p.v.isFinite,
    );
    if (!finite) throw ArgumentError('non-finite value at frame $i');
    if (i > 0 && frame.t <= frames[i - 1].t) {
      throw ArgumentError('time does not increase at frame $i');
    }
  }

  final csv = [csvHeader(), ...frames.map(_csvRow)].join('\n');
  final json = const JsonEncoder.withIndent('  ').convert({
    'subject': context.subject,
    'exercise': context.exercise,
    'view': context.view,
    'source': context.source,
    'device': context.device,
    'fps': double.parse(measuredFps(frames)!.toStringAsFixed(2)),
    'consent': context.consent,
    'width': first.width,
    'height': first.height,
    'expected_reps': ?context.expectedReps,
    'scripted_fault': ?context.scriptedFault,
    'camera_lens': ?context.cameraLens,
  });
  return EncodedRecording('$csv\n', '$json\n');
}

/// `rec_<YYYYMMDD>_<subject>_<exercise>_<view>_<source>`, with `_2`, `_3`, ... when a
/// recording of that name already exists.
String recordingName(
  DateTime date,
  RecordingContext context, {
  required bool Function(String name) exists,
}) {
  String two(int value) => value.toString().padLeft(2, '0');
  final base =
      'rec_${date.year}${two(date.month)}${two(date.day)}_${context.subject}_'
      '${context.exercise}_${context.view}_${context.source}';
  var name = base;
  for (var i = 2; exists(name); i++) {
    name = '${base}_$i';
  }
  return name;
}
