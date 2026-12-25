import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/countdown.dart';

void main() {
  test('counts down once per tick and stops at zero', () {
    final countdown = Countdown(3);
    expect(countdown.remaining, 3);
    expect(
      [countdown.tick(), countdown.tick(), countdown.tick()],
      [false, false, true],
    );
    expect(countdown.remaining, 0);
    countdown.tick();
    expect(countdown.remaining, 0); // never negative
  });

  test('a zero countdown is done at once', () {
    expect(Countdown(0).done, isTrue);
  });
}
