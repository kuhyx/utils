import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:plain_docs/src/home.dart';

/// One word or sign as spaCy sees it; `head` is the place of its parent.
typedef Token = ({
  String text,
  String lemma,
  String norm,
  String pos,
  String dep,
  int head,
});

/// The tree of a text, and the place of the root of each sentence.
class Parsed {
  Parsed._(Map<dynamic, dynamic> told)
    : tokens = [
        for (final token in told['tokens'] as List)
          if (token case [
            final String text,
            final String lemma,
            final String norm,
            final String pos,
            final String dep,
            final int head,
          ])
            (
              text: text,
              lemma: lemma,
              norm: norm,
              pos: pos,
              dep: dep,
              head: head,
            ),
      ],
      roots = (told['roots'] as List).cast();

  /// The words and signs.
  final List<Token> tokens;

  /// The places of the roots.
  final List<int> roots;

  /// The places of what hangs on the token at [place].
  Iterable<int> children(int place) sync* {
    for (final (index, token) in tokens.indexed) {
      if (token.head == place && index != place) yield index;
    }
  }
}

/// The parser cannot run here; [message] says why.
class ParserFailed implements Exception {
  /// With a reason.
  const ParserFailed(this.message);

  /// The reason, in words.
  final String message;
}

/// The Python worker of a [Home]: it starts at the first question and stays, as
/// its models take most of a second to load.
class Parser {
  /// None runs yet.
  Parser(this._home);

  final Home _home;
  Process? _process;
  late StreamIterator<String> _answers;
  late Future<String> _errors;

  Future<Process> _start() async {
    final Process process;
    try {
      // -P: no module of the folder that is checked gets in.
      process = await Process.start(
        _home.python,
        ['-P', '-m', 'plain_docs.parse_worker'],
        environment: {'PYTHONPATH': _home.path},
      );
    } on ProcessException {
      throw ParserFailed(
        'plain-docs is not installed at ${_home.python}\n'
        '       Run ${_home.path}/install.sh',
      );
    }
    process.stdin.done.ignore();
    _answers = StreamIterator(
      process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    _errors = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    return process;
  }

  /// The trees of [texts], which are grouped by language.
  ///
  /// Throws [ParserFailed].
  Future<Map<String, List<Parsed>>> parse(
    Map<String, List<String>> texts,
  ) async {
    final process = _process ??= await _start();
    process.stdin.add(utf8.encode('${jsonEncode(texts)}\n'));
    if (!await _answers.moveNext()) {
      throw ParserFailed('the parser failed\n${(await _errors).trimRight()}');
    }
    final told = jsonDecode(_answers.current) as Map<String, dynamic>;
    return {
      for (final MapEntry(:key, :value) in told.entries)
        key: [for (final text in value as List) Parsed._(text as Map)],
    };
  }

  /// Ends the worker. An answer that nobody waits for would keep the program
  /// alive, so its stream ends too.
  Future<void> close() async {
    if (_process case final process?) {
      process.kill();
      await _answers.cancel();
    }
  }
}
