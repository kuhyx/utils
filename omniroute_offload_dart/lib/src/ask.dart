import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:args/args.dart';
import 'package:kuhy_credit_dart/kuhy_credit_dart.dart';
import 'package:omniroute_offload/src/api.dart';
import 'package:omniroute_offload/src/privacy.dart';
import 'package:python_compat/python_compat.dart';

const int _partLength = 60000;
const int _atOnce = 8;
const Duration _patience = Duration(seconds: 40);
const String _role =
    'You are a careful assistant. Answer only from the given material, say so '
    'when it does not contain the answer, and keep the answer short and exact.';

final ArgParser _parser = ArgParser()
  ..addFlag('help', abbr: 'h', negatable: false, help: 'show this text')
  ..addMultiOption(
    'file',
    abbr: 'f',
    splitCommas: false,
    help: 'attach a file (repeatable)',
  )
  ..addOption('model', abbr: 'm', defaultsTo: comboName)
  ..addOption('max-tokens', defaultsTo: '4000')
  ..addFlag(
    'force',
    negatable: false,
    help: 'skip path/repo checks (never the credential scan)',
  );

String get _usage =>
    '''
usage: free-llm [options] <question or instruction>

Asks the free-model chain behind OmniRoute and prints only the answer, so that
big logs, files and pages stay out of the context of Claude. What is piped in
is attached. A long input is asked about part by part, then merged.

${_parser.usage}

exit: 0 answer printed | 2 refused (privacy) | 3 gateway/model failure

${creditLine()}''';

/// The text may not go to the free models.
class _Refused implements Exception {
  const _Refused(this.why);

  final String why;
}

/// Runs the `free-llm` command in [arguments] and returns the exit code.
///
/// [piped] is what comes in on stdin, null for a terminal. A test sets
/// [server] and the [privacy] rules.
Future<int> runAsk(
  List<String> arguments, {
  required Stream<List<int>>? piped,
  Map<String, String>? environment,
  Privacy? privacy,
  String server = 'http://127.0.0.1:20128',
  StringSink? out,
  StringSink? err,
}) async {
  final complain = err ?? stderr;
  try {
    final options = _parser.parse(arguments);
    if (options.flag('help')) {
      (out ?? stdout).writeln(_usage);
      return 0;
    }
    final tokens = int.tryParse(options.option('max-tokens')!);
    if (tokens == null) {
      throw const FormatException('--max-tokens takes a whole number');
    }
    if (options.rest.length != 1) {
      throw const FormatException('one question, in quotes');
    }
    final question = options.rest.single;
    final material = await _gather(
      options.multiOption('file'),
      piped,
      options.flag('force')
          ? null
          : privacy ?? Privacy(environment: environment),
    );
    if (secretRefusal('$material\n$question') case final why?) {
      throw _Refused(why);
    }
    final home = (environment ?? Platform.environment)['HOME'];
    final model = _Model(
      server,
      File('$home/.config/omniroute/api_key').readAsStringSync().trim(),
      options.option('model')!,
      tokens,
      complain,
    );
    (out ?? stdout).writeln(await _answer(material, question, model));
    return 0;
  } on FormatException catch (error) {
    complain.writeln('free-llm: ${error.message}\n\n$_usage');
    return 2;
  } on _Refused catch (refusal) {
    complain.writeln('free-llm refused: ${refusal.why}');
    return 2;
  } on Exception catch (error) {
    complain.writeln('free-llm failed: $error');
    return 3;
  }
}

/// The files and what was piped in, each under its name.
Future<String> _gather(
  List<String> files,
  Stream<List<int>>? piped,
  Privacy? privacy,
) async {
  final parts = <String>[];
  for (final given in files) {
    final file = PythonPath(given).text;
    if (await privacy?.fileRefusal(file) case final why?) throw _Refused(why);
    try {
      final text = _text(File(file).readAsBytesSync());
      parts.add('=== ${PythonPath(file).name} ===\n$text');
    } on FileSystemException catch (error) {
      throw _Refused('cannot read $file: ${error.osError?.message}');
    }
  }
  if (piped != null) {
    final text = _text([for (final part in await piped.toList()) ...part]);
    if (text.isNotEmpty) parts.add('=== stdin ===\n$text');
  }
  return parts.join('\n\n');
}

/// Python's `read_text(errors='replace')`.
String _text(List<int> bytes) =>
    utf8.decode(bytes, allowMalformed: true).replaceAll(RegExp(r'\r\n?'), '\n');

/// The pieces of [text], each of at most [size] characters and cut at the end
/// of a line where there is one.
List<String> partsOf(String text, {int size = _partLength}) {
  final runes = text.runes.toList();
  final parts = <String>[];
  for (var start = 0; start < runes.length;) {
    var end = min(start + size, runes.length);
    if (end < runes.length) {
      final line = runes.lastIndexOf(0x0a, end - 1);
      if (line > start) end = line + 1;
    }
    parts.add(String.fromCharCodes(runes, start, end));
    start = end;
  }
  return parts;
}

Future<String> _answer(String material, String question, _Model model) async {
  final parts = partsOf(material);
  if (parts.length < 2) {
    return await model.ask(
      material.isEmpty ? question : '$material\n\n$question',
    );
  }
  final answers = List.filled(parts.length, '');
  var next = 0;
  Future<void> work() async {
    while (next < parts.length) {
      final at = next++;
      answers[at] = await model.ask(
        '${parts[at]}\n\n(This is one part of a larger input.) $question',
      );
    }
  }

  try {
    await Future.wait([for (var i = 0; i < _atOnce; i++) work()]);
  } finally {
    // After a failure nobody asks about the parts that are left.
    next = parts.length;
  }
  final merged = [
    for (final (at, answer) in answers.indexed)
      '--- part ${at + 1}/${parts.length} ---\n$answer',
  ].join('\n\n');
  return await model.ask(
    'Partial answers, one per part of the input:\n$merged\n\n'
    'Merge them into one answer to: $question',
  );
}

class _Model {
  _Model(this._server, this._key, this._name, this._tokens, this._log);

  final String _server;
  final String _key;
  final String _name;
  final int _tokens;
  final StringSink _log;

  Future<String> ask(String content) async {
    final reply = await _send(content);
    final text = answerIn(reply);
    final fields = reply is Map<String, Object?>
        ? reply
        : const <String, Object?>{};
    final who = pythonStrOf(fields['model']);
    if (text == null) throw ApiException('no answer in the reply from $who');
    if (text.isEmpty) throw ApiException('empty answer from $who');
    final usage = fields['usage'];
    String count(String name) => pythonStrOf(usage is Map ? usage[name] : null);
    _log.writeln(
      '[free-llm $who in=${count('prompt_tokens')} '
      'out=${count('completion_tokens')}]',
    );
    return text;
  }

  Future<Object?> _send(String content) async {
    try {
      return await call(
        '$_server/v1/chat/completions',
        body: {
          'model': _name,
          'max_tokens': _tokens,
          'messages': [
            {'role': 'system', 'content': _role},
            {'role': 'user', 'content': content},
          ],
        },
        headers: {'authorization': 'Bearer $_key'},
        limit: _patience,
      );
    } on HttpFailure catch (error) {
      final body = String.fromCharCodes(error.body.runes.take(200));
      throw ApiException('gateway ${error.code}: $body');
    } on Unreachable catch (error) {
      throw ApiException(
        'gateway unreachable (${error.reason}); start it with '
        '~/src/omniroute-tetris-test/start.sh',
      );
    }
  }
}
