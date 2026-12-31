/// A sick day was not added, changed or removed, and why.
///
/// It is a rule and not a bug: show [message] to the person who asked.
sealed class SickDayException implements Exception {
  SickDayException(this.message);

  /// The reason, for the person at the terminal.
  final String message;

  @override
  String toString() => message;
}

/// A past day can be neither added nor changed nor removed.
///
/// Without this rule a gate that fired and was failed could be erased.
final class PastDateException extends SickDayException {
  /// Says so in [message].
  PastDateException(super.message);
}

/// The day is a sick day already.
final class AlreadySickException extends SickDayException {
  /// Says so in [message].
  AlreadySickException(super.message);
}

/// The day is not a sick day, so there is nothing to change or remove.
final class NotSickException extends SickDayException {
  /// Says so in [message].
  NotSickException(super.message);
}

/// The day is a free day, and no date is in both pools.
final class FreeDayConflictException extends SickDayException {
  /// Says so in [message].
  FreeDayConflictException(super.message);
}

/// The pool of free days cannot be read, so the day was not added.
///
/// "Could not check" must not pass as "not free".
final class ConflictCheckUnavailableException extends SickDayException {
  /// Says so in [message].
  ConflictCheckUnavailableException(super.message);
}
