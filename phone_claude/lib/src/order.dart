/// Desktop first, then the phone, and never both.
library;

import 'dart:async';

import 'package:phone_claude/src/client.dart';
import 'package:phone_claude/src/types.dart';

/// A result and who gave it.
class Answered<T> {
  /// Creates it.
  const Answered(this.value, this.by, [this.answer]);

  /// The result.
  final T value;

  /// Who gave it.
  final AnsweredBy by;

  /// The phone's raw answer; null when the desktop answered.
  final PhoneAnswer? answer;
}

/// Runs [desktop]; when the PC is unreachable, asks the phone instead.
///
/// The PC counts as unreachable when [desktop] throws an error that
/// [unreachable] accepts, which must be false whenever the PC may have begun.
///
/// An app with a queue also gives [patience] and [withdraw]: the phone is
/// tried when [desktop] has not completed within [patience], too. [withdraw]
/// removes the queued request and returns whether it did; when it could not,
/// this keeps waiting for the desktop, so nothing runs twice. If the phone
/// then throws after a successful [withdraw], queue the request again if the
/// PC should still do it.
///
/// Where the phone cannot answer (no claude-phone, not logged in and no
/// model, ...), nothing is withdrawn and the desktop's result or error comes
/// through.
Future<Answered<T>> askInOrder<T>({
  required Future<T> Function() desktop,
  required PhoneAsk phone,
  required T Function(PhoneAnswer answer) read,
  required bool Function(Object error) unreachable,
  Future<bool> Function()? withdraw,
  Duration? patience,
  void Function(PhoneState state)? onState,
}) async {
  // Future.sync: a desktop that throws at once still reaches the fallback.
  final running = Future.sync(desktop);
  try {
    // Without withdraw a running request cannot be abandoned.
    final value = patience == null || withdraw == null
        ? await running
        : await running.timeout(patience, onTimeout: () => throw const _Slow());
    return Answered(value, AnsweredBy.desktop);
  } on Object catch (error, stack) {
    final slow = error is _Slow;
    if (!slow && !unreachable(error)) rethrow;
    final claude = PhoneClaude.instance;
    Future<Answered<T>> stay() async {
      if (!slow) Error.throwWithStackTrace(error, stack);
      return Answered(await running, AnsweredBy.desktop);
    }

    try {
      if (!(await claude.status()).canAnswer(phone.engine)) return await stay();
    } on PhoneClaudeException {
      return await stay();
    }
    if (withdraw != null) {
      var withdrawn = false;
      try {
        withdrawn = await withdraw();
      } on Object {
        // Unknown counts as not withdrawn.
      }
      if (!withdrawn) return await stay();
    }
    // The desktop request is gone; its late result or error is not wanted.
    running.ignore();
    final answer = await claude.ask(phone, onState: onState);
    return Answered(read(answer), answer.by, answer);
  }
}

class _Slow implements Exception {
  const _Slow();
}
