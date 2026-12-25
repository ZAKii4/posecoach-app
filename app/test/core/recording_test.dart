import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/recording.dart';

PoseFrame frame(int t) => PoseFrame(
  t,
  List.generate(33, (i) => Landmark(i / 100, 0.5, -0.25, 0.75)),
  480,
  640,
);

RecordingContext context({bool consent = true, String subject = 's01'}) =>
    RecordingContext(
      subject: subject,
      exercise: 'squat',
      view: 'profil',
      source: 'mlkit',
      device: 'iPhone',
      consent: consent,
    );

void main() {
  scenarioTests();
  test('header has the 133 columns of the design document', () {
    final columns = csvHeader().split(',');
    expect(columns.length, 133);
    expect(columns.take(5), ['t', 'x0', 'y0', 'z0', 'v0']);
    expect(columns.last, 'v32');
  });

  test('csv and context match the fixture read by the Python lab', () {
    final recording = encodeRecording([
      frame(0),
      frame(40000),
      frame(80000),
    ], context());
    final fixtures = Directory('test/fixtures');
    expect(
      recording.csv,
      File('${fixtures.path}/dart_recording.csv').readAsStringSync(),
    );
    expect(
      recording.json,
      File('${fixtures.path}/dart_recording.json').readAsStringSync(),
    );
  });

  test('fps is measured from the timestamps', () {
    expect(
      measuredFps([frame(0), frame(40000), frame(80000)]),
      closeTo(25, 1e-9),
    );
    expect(measuredFps([frame(0)]), isNull);
  });

  test('recording without consent is refused', () {
    expect(
      () => encodeRecording([frame(0), frame(1)], context(consent: false)),
      throwsArgumentError,
    );
  });

  test('subject must be a pseudonym', () {
    expect(
      () => encodeRecording([frame(0), frame(1)], context(subject: 'Karim')),
      throwsArgumentError,
    );
  });

  test('fewer than two frames cannot be exported', () {
    expect(() => encodeRecording([frame(0)], context()), throwsArgumentError);
  });

  test('frames must have 33 points, increasing time and one image size', () {
    final short = PoseFrame(1, const [Landmark(0, 0, 0, 0)], 480, 640);
    final resized = PoseFrame(1, frame(1).landmarks, 640, 480);
    for (final bad in [short, frame(0), resized]) {
      expect(
        () => encodeRecording([frame(0), bad], context()),
        throwsArgumentError,
      );
    }
  });

  test('non-finite values are refused, like in the Python lab', () {
    for (final bad in [double.nan, double.infinity]) {
      final broken = PoseFrame(
        33000,
        List.generate(33, (i) => Landmark(0.5, 0.5, 0, i == 7 ? bad : 1)),
        480,
        640,
      );
      expect(
        () => encodeRecording([frame(0), broken], context()),
        throwsArgumentError,
      );
    }
  });

  test('file name follows the design document and never overwrites', () {
    final date = DateTime(2026, 12, 1);
    expect(
      recordingName(date, context(), exists: (_) => false),
      'rec_20261201_s01_squat_profil_mlkit',
    );
    final taken = {
      'rec_20261201_s01_squat_profil_mlkit',
      'rec_20261201_s01_squat_profil_mlkit_2',
    };
    expect(
      recordingName(date, context(), exists: taken.contains),
      'rec_20261201_s01_squat_profil_mlkit_3',
    );
  });
}

void scenarioTests() {
  RecordingContext scripted({
    String exercise = 'squat',
    int? expectedReps,
    String? scriptedFault,
  }) => RecordingContext(
    subject: 's01',
    exercise: exercise,
    view: 'face',
    source: 'mlkit',
    device: 'iPhone',
    consent: true,
    expectedReps: expectedReps,
    scriptedFault: scriptedFault,
  );
  final frames = [frame(0), frame(40000)];

  test('the shooting scenario is written in the context', () {
    final json = jsonDecode(
      encodeRecording(
        frames,
        scripted(expectedReps: 8, scriptedFault: 'knees_in'),
      ).json,
    );
    expect(json['expected_reps'], 8);
    expect(json['scripted_fault'], 'knees_in');
  });

  test('without a scenario the context has no such key', () {
    final json = jsonDecode(encodeRecording(frames, scripted()).json) as Map;
    expect(json.containsKey('expected_reps'), isFalse);
    expect(json.containsKey('scripted_fault'), isFalse);
  });

  test('every exercise of the lab screen is accepted, others are refused', () {
    for (final exercise in recordableExercises) {
      expect(
        () => encodeRecording(frames, scripted(exercise: exercise)),
        returnsNormally,
      );
    }
    expect(
      () => encodeRecording(frames, scripted(exercise: 'lunge')),
      throwsArgumentError,
    );
    expect(
      () => encodeRecording(frames, scripted(scriptedFault: 'deep')),
      throwsArgumentError,
    );
    expect(
      () => encodeRecording(frames, scripted(expectedReps: -1)),
      throwsArgumentError,
    );
  });
}
