/// Frames in a second when nobody asks for another number.
const int defaultFps = 30;

/// What the command line asks of one run.
class RunOptions {
  /// Creates the options.
  const RunOptions({
    this.force = false,
    this.session = '',
    this.audio = 'default',
    this.fps = defaultFps,
    this.maxSeconds = 0,
  });

  /// Records the run of a bot or a test too; only for tests.
  final bool force;

  /// The id of the session, or nothing for a new one.
  final String session;

  /// `default`, `lavfi` for the silence of a test, or a source of pulse.
  final String audio;

  /// Frames in a second.
  final int fps;

  /// Stops the game so long after the recording began; 0 never does. Only for
  /// tests.
  final double maxSeconds;
}
