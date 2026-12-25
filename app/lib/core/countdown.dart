/// A countdown before a recording starts, so a person filming alone can get in place.
library;

class Countdown {
  Countdown(this.seconds) : assert(seconds >= 0);

  final int seconds;
  int _elapsed = 0;

  /// Seconds still to wait (shown on screen).
  int get remaining => seconds - _elapsed;

  bool get done => remaining <= 0;

  /// One second has passed; returns true once the countdown has reached zero.
  bool tick() {
    if (!done) _elapsed++;
    return done;
  }
}
