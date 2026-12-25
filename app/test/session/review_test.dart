// Lot 2, F6: replay of the best and the worst repetition after the session.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/review.dart';
import 'package:posecoach/session/session_controller.dart';

import 'session_controller_test.dart' show frameOf;

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );
  final scenarios = fixture['scenarios'] as Map;

  SessionController played(String scenario, String view) {
    final c = SessionController(thresholds, exercise: scenario, view: view);
    for (final row in (scenarios[scenario] as Map)['frames'] as List) {
      final t = row[0] as int;
      c.process(frameOf(row[1] as List, t, fixture), t);
    }
    return c;
  }

  test('each clip holds the images of its own repetition only', () {
    final c = played('squat', 'profil');
    final review = c.review();
    for (final clip in [review.best!, review.worst!]) {
      final rep = c.reps[clip.index];
      expect(clip.frames, isNotEmpty);
      expect(clip.frames.first.t, greaterThanOrEqualTo(rep.startT));
      expect(clip.frames.last.t, lessThanOrEqualTo(rep.endT));
    }
  });

  test('squat from the side: best = the clean rep, worst = the uncounted one', () {
    // #0 counted with "trunk", #1 not counted ("depth"), #2 counted and clean.
    final review = played('squat', 'profil').review();
    expect(review.best!.index, 2);
    expect(
      review.worst!.index,
      1,
    ); // not counted comes before counted-with-errors
    expect(review.worst!.rep.errors, contains('depth'));
  });

  test(
    'from the front no posture rule fires: worst is still the uncounted one',
    () {
      final review = played('squat', 'face').review();
      expect(review.worst!.index, 1);
      expect(review.best!.rep.clean, isTrue);
    },
  );

  test('no clean repetition: no best, and nothing to compare with', () {
    final review = SessionReview.choose(const [], const []);
    expect(review.best, isNull);
    expect(review.worst, isNull);
  });

  test(
    'a clip compared with itself puts the ghost exactly on the skeleton',
    () {
      final review = played('squat', 'profil').review();
      final clip = review.best!;
      final track = ghostTrack(clip, clip, thresholds, 'squat');
      expect(track.length, clip.frames.length);
      for (var i = 0; i < clip.frames.length; i++) {
        final ghost = track[i];
        if (ghost == null) continue;
        final frame = clip.frames[i];
        for (final k in const [11, 23, 25, 27]) {
          final g = ghost[k];
          if (g == null) continue;
          expect(
            g.$1,
            closeTo(frame.landmarks[k].x, 1e-9),
            reason: 'image $i point $k',
          );
          expect(
            g.$2,
            closeTo(frame.landmarks[k].y, 1e-9),
            reason: 'image $i point $k',
          );
        }
      }
      expect(track.whereType<List>(), isNotEmpty);
    },
  );
}
