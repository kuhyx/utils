/// A change or a question that the rules of the projects refuse.
class FocusProjectException implements Exception {
  /// A refusal that [message] explains.
  const FocusProjectException(this.message);

  /// Why, for a person to read.
  final String message;

  @override
  String toString() => message;
}

/// `projects.json` is unreadable, malformed or contradicts itself.
class RegistryException extends FocusProjectException {
  /// A broken registry, as [message] says.
  const RegistryException(super.message);
}

/// No project has this id.
class UnknownProjectException extends FocusProjectException {
  /// No project is called [id].
  const UnknownProjectException(this.id) : super('no such project: $id');

  /// The id that was asked for.
  final String id;
}

/// The ledger or its key cannot be used: it is never emptied in silence.
class LedgerException implements Exception {
  /// A broken ledger, as [message] says.
  const LedgerException(this.message);

  /// What is wrong, for a person to read.
  final String message;

  @override
  String toString() => message;
}
