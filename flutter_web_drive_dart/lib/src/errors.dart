/// The step ran and its check failed: not found, too late, the page threw.
const int exitFail = 1;

/// Bad arguments.
const int exitUsage = 2;

/// No browser of ours can be reached: not started, crashed, gone.
const int exitBrowser = 3;

/// The port belongs to a browser that we must not drive.
const int exitUnsafe = 4;

/// A verb failed at [step]; [code] becomes the exit code.
class DriveError implements Exception {
  /// Creates the error.
  const DriveError(this.step, this.message, [this.code = exitFail]);

  /// The step that failed.
  final String step;

  /// Why, in one line.
  final String message;

  /// The exit code of the program.
  final int code;

  @override
  String toString() => '$step failed: $message';
}
