/// A free day was not marked or not given back, and why.
///
/// It is a rule and not a bug: show [message] to the person who asked.
sealed class FreeDayException implements Exception {
  FreeDayException(this.message);

  /// The reason, for the person at the terminal.
  final String message;

  @override
  String toString() => message;
}

/// A past day cannot become free.
///
/// Without this rule a gate that fired and was failed could be erased.
final class PastDateException extends FreeDayException {
  /// Says so in [message].
  PastDateException(super.message);
}

/// The year has no free days left.
final class BudgetExhaustedException extends FreeDayException {
  /// Says so in [message].
  BudgetExhaustedException(super.message);
}

/// The day is free already.
final class AlreadyFreeException extends FreeDayException {
  /// Says so in [message].
  AlreadyFreeException(super.message);
}

/// The day is not free, so nothing can be given back.
final class NotFreeException extends FreeDayException {
  /// Says so in [message].
  NotFreeException(super.message);
}

/// The day is a sick day, and no date is in both pools.
final class SickDayConflictException extends FreeDayException {
  /// Says so in [message].
  SickDayConflictException(super.message);
}
