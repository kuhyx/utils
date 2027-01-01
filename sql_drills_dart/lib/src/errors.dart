/// What this package throws: one line for the person at the other end.
sealed class SqlDrillsError implements Exception {
  const SqlDrillsError(this.message);

  /// What to tell the person.
  final String message;

  @override
  String toString() => message;
}

/// Docker or the database in it did not do its part.
final class EngineError extends SqlDrillsError {
  /// With the words for the person.
  const EngineError(super.message, {this.timedOut = false});

  /// Whether it only took too long.
  final bool timedOut;
}

/// Neither `mysql` nor `postgresql`.
final class DialectError extends SqlDrillsError {
  /// With the words for the person.
  const DialectError(super.message);
}

/// There is no drill of that name.
final class UnknownDrillError extends SqlDrillsError {
  /// With the words for the person.
  const UnknownDrillError(super.message);
}

/// A prediction for a drill that asks for a query.
final class DrillKindError extends SqlDrillsError {
  /// With the words for the person.
  const DrillKindError(super.message);
}

/// A drill folder with a file that is missing or not what it must be.
final class BrokenDrillError extends SqlDrillsError {
  /// With the words for the person.
  const BrokenDrillError(super.message);
}

/// A made-up drill that cannot be used.
final class SpecError extends SqlDrillsError {
  /// With the words for the person.
  const SpecError(super.message);
}

/// A statement without examples that can be read.
final class NoExamplesError extends SqlDrillsError {
  /// With the words for the person.
  const NoExamplesError(super.message);
}

/// The statement of a problem could not be fetched.
final class ProblemUnavailableError extends SqlDrillsError {
  /// With the words for the person.
  const ProblemUnavailableError(super.message);
}
