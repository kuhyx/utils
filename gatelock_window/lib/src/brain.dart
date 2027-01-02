/// The rules of a lock whose window is a program of its own: another program,
/// which started this one, and talks with it in lines of JSON. What to show
/// comes in, what the user did goes out. The other end is
/// `gatelock/flutter_window.py`.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

/// What the program behind the window wants to be seen.
class Brain extends ChangeNotifier {
  /// Listens to [input], and writes each event with [write]. [onGone] runs once
  /// when the other program wants the window closed, or is no more.
  new(
    Stream<List<int>> input, {
    required this.write,
    required this.onGone,
    required this.warn,
  }) {
    input
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_take, onError: _broken, onDone: _end);
  }

  /// Writes one line to the other program.
  final void Function(String line) write;

  /// Closes the window.
  final VoidCallback onGone;

  /// Takes the message of what went wrong.
  final void Function(String message) warn;

  final Completer<void> _ready = Completer();
  bool _gone = false;

  /// What to show; empty before [ready].
  Map<String, Object?> get state => _state;
  Map<String, Object?> _state = const {};

  /// Done when there is something to show, or nothing will ever come.
  Future<void> get ready => _ready.future;

  /// Whether the other program is done with this window.
  bool get gone => _gone;

  void _take(String line) {
    if (_gone) return;
    final Object? said;
    try {
      said = jsonDecode(line);
    } on FormatException catch (error) {
      // The next line has all of the state again.
      return warn('not understood: $error');
    }
    if (said case {'state': final Map<String, Object?> state}) {
      _state = state;
      notifyListeners();
      if (!_ready.isCompleted) _ready.complete();
    } else if (said case {'close': true}) {
      _end();
    } else {
      warn('not understood: $line');
    }
  }

  void _broken(Object error) {
    warn('the rules cannot be heard: $error');
    _end();
  }

  void _end() {
    if (_gone) return;
    _gone = true;
    if (!_ready.isCompleted) _ready.complete();
    onGone();
  }

  /// Tells that the user did [what], with its details in [more].
  void say(String what, [Map<String, Object?> more = const {}]) =>
      write(jsonEncode({'event': what, ...more}));
}
