import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/fps_meter.dart';

void main() {
  test('rate over the last window of timestamps in microseconds', () {
    final meter = FpsMeter(window: 4);
    expect(meter.tick(0), isNull);
    expect(meter.tick(50000), closeTo(20, 1e-9));
    for (var t = 90000; t <= 210000; t += 40000) {
      meter.tick(t);
    }
    expect(meter.tick(250000), closeTo(25, 1e-9));
  });

  test('reset forgets old timestamps', () {
    final meter = FpsMeter(window: 4)
      ..tick(0)
      ..tick(1)
      ..reset();
    expect(meter.tick(100), isNull);
  });
}
