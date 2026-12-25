import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/recording.dart';
import 'package:posecoach/replay/csv_source.dart';

PoseFrame frame(int t, double shift) => PoseFrame(
  t,
  [
    for (var i = 0; i < landmarkCount; i++)
      Landmark(0.1 + shift, 0.2, -0.3, 0.9),
  ],
  480,
  640,
);

void main() {
  final context = const RecordingContext(
    subject: 's01',
    exercise: 'squat',
    view: 'profil',
    source: 'mlkit',
    device: 'iPhone',
    consent: true,
  );

  test('what the Lab screen writes is read back identically', () {
    final frames = [frame(1000, 0), frame(41000, 0.01), frame(81000, 0.02)];
    final csv = encodeRecording(frames, context).csv;
    final back = decodeRecording(csv, width: 480, height: 640);
    expect(back.length, 3);
    for (var i = 0; i < 3; i++) {
      expect(back[i].t, frames[i].t);
      expect(back[i].landmarks[7].x, frames[i].landmarks[7].x);
      expect(back[i].landmarks[7].v, 0.9);
    }
  });

  test('a truncated row is refused', () {
    final csv = encodeRecording([frame(1, 0), frame(2, 0)], context).csv;
    final lines = csv.trim().split('\n');
    final broken = [
      lines[0],
      lines[1],
      lines[2].split(',').take(50).join(','),
    ].join('\n');
    expect(
      () => decodeRecording(broken, width: 480, height: 640),
      throwsFormatException,
    );
  });

  test('a time that does not increase is refused', () {
    final csv = encodeRecording([frame(1, 0), frame(2, 0)], context).csv;
    final lines = csv.trim().split('\n');
    final broken = [lines[0], lines[1], lines[1]].join('\n');
    expect(
      () => decodeRecording(broken, width: 480, height: 640),
      throwsFormatException,
    );
  });

  test('replay emits every frame in order', () async {
    final frames = [frame(0, 0), frame(10, 0), frame(20, 0)];
    final seen = await replay(frames, speed: 1e6).map((f) => f.t).toList();
    expect(seen, [0, 10, 20]);
  });
}
