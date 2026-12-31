/// A failure of the network (refused, timeout, budget): no verdict.
class Undeterminable implements Exception {
  /// Creates one with its [reason].
  const Undeterminable(this.reason);

  /// What went wrong.
  final String reason;

  @override
  String toString() => reason;
}

/// Prints the result lines and decides the exit code.
///
/// Every check counts, whatever its strength in the spec (MUST, SHOULD, MAY):
/// one FAIL fails the run. A SKIP never does.
class Report {
  /// Creates a report that writes to [out].
  Report(this.out);

  /// Where the lines go.
  final StringSink out;

  bool _failed = false;
  bool _undetermined = false;

  void _emit(String status, String id, String message) =>
      out.writeln('$status $id $message');

  /// Prints a PASS line.
  void ok(String id, String message) => _emit('PASS', id, message);

  /// Prints a FAIL line.
  void fail(String id, String message) {
    _failed = true;
    _emit('FAIL', id, message);
  }

  /// Prints a SKIP line.
  void skip(String id, String message) => _emit('SKIP', id, message);

  /// FAIL with all [problems], or PASS with [passed] if there are none.
  void verdict(String id, List<String> problems, String passed) =>
      problems.isEmpty ? ok(id, passed) : fail(id, problems.join('; '));

  /// Runs [check]; a network failure in it becomes a SKIP.
  Future<void> guard(String id, Future<void> Function() check) async {
    try {
      await check();
    } on Undeterminable catch (error) {
      _undetermined = true;
      skip(id, 'undeterminable (network): $error');
    }
  }

  /// 0 all pass, 1 any FAIL, 3 no FAIL but something could not be checked.
  int get exitCode => _failed ? 1 : (_undetermined ? 3 : 0);
}

/// The first four [items], and how many more there are.
String summarize(List<String> items) {
  final more = items.length > 4 ? ' (+${items.length - 4} more)' : '';
  return '${items.take(4).join(', ')}$more';
}
