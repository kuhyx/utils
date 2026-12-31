/// A clock that only goes forward, for waits: a step of the wall clock at
/// login is not a wait.
library;

final Stopwatch _running = Stopwatch()..start();

/// The time since the first look at this clock.
Duration elapsedSoFar() => _running.elapsed;

/// [time] in whole seconds, as Python's `%.0f`: a half goes to the even one.
String secondsText(Duration time) {
  const second = Duration.microsecondsPerSecond;
  final whole = time.inMicroseconds ~/ second;
  final rest = time.inMicroseconds.remainder(second) * 2;
  final up = rest > second || (rest == second && whole.isOdd);
  return '${up ? whole + 1 : whole}';
}
