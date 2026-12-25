// The ground of the jump squat: a longer torso or a step back must not freeze the counter.
// Same samples as tests/test_jump.py.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/rep_counter.dart';
import 'package:posecoach/core/features.dart';
import 'package:posecoach/core/thresholds.dart';

typedef Sample = (double knee, double ankle);

const stand = <Sample>[(170, 4), (170, 4), (170, 4), (170, 4), (170, 4)];
const prepare = <Sample>[
  (140, 4),
  (110, 4),
  (90, 4),
  (90, 4),
  (130, 4),
  (170, 4),
];
const flight = <Sample>[(175, 3.6), (175, 3.6), (175, 3.6)];
const landing = <Sample>[
  (150, 4),
  (110, 4),
  (110, 4),
  (140, 4),
  (170, 4),
  (170, 4),
  (170, 4),
  (170, 4),
];
const jump = [...prepare, ...flight, ...landing];

List<(double, double, double)> pixels(
  List<Sample> samples, {
  double ground = 400,
  double torso = 100,
}) => [
  for (final (knee, ankle) in samples)
    (knee, ground - (4 - ankle) * 100, torso),
];

int count(List<(double, double, double)> samples) {
  final counter = RepCounter(
    Thresholds.parse(File('assets/thresholds.json').readAsStringSync()),
  );
  for (final (i, (knee, ankle, torso)) in samples.indexed) {
    counter.update(
      Features(
        i * 100000,
        {'knee_l': knee, 'knee_r': knee},
        const {},
        {'ankle_y': ankle / torso, 'torso_px': torso},
      ),
      'jump_squat',
    );
  }
  return counter.count;
}

void main() {
  test('a longer torso seen in flight does not move the ground', () {
    expect(
      count([
        ...pixels([...stand, ...prepare, flight.first]),
        ...pixels([
          ...flight.skip(1),
          ...landing,
          ...jump,
          ...jump,
        ], torso: 104),
      ]),
      3,
    );
  });

  test('a step back between two jumps does not freeze the counter', () {
    expect(
      count([
        ...pixels([...stand, ...jump]),
        ...pixels([
          for (var i = 0; i < 15; i++) (170, 4),
          ...jump,
          ...jump,
        ], ground: 370),
      ]),
      3,
    );
  });

  test('a step back while bending loses one jump at most', () {
    expect(
      count([
        ...pixels([...stand, ...prepare.take(3)]),
        ...pixels([
          for (var i = 0; i < 15; i++) (170, 4),
          ...jump,
          ...jump,
          ...jump,
        ], ground: 370),
      ]),
      3,
    );
  });
}
