import 'dart:convert';
import 'dart:io';

import 'package:omniroute_offload/src/privacy.dart';
import 'package:python_compat/python_compat.dart';

const int _bigFile = 60000;

/// The advice for the tool call in [payload] of a PreToolUse hook; null for
/// none.
///
/// It is for a `Read` of a whole big file that may go to the free models. It
/// never blocks: who edits a big file still has to read it.
Future<String?> readAdvice(Object? payload, Privacy privacy) async {
  if (payload case {
    'tool_name': 'Read',
    'tool_input': final Map<String, Object?> input,
  } when !input.containsKey('limit') && !input.containsKey('offset')) {
    final path = PythonPath(pythonStrOf(input['file_path'] ?? '')).text;
    final found = FileStat.statSync(path);
    if (found.type == FileSystemEntityType.notFound || found.size <= _bigFile) {
      return null;
    }
    if (await privacy.fileRefusal(path) != null) return null;
    return '$path is ${found.size ~/ 1000} KB (~${found.size ~/ 4000}k '
        'tokens). If you only need to understand or summarize it (not edit '
        'it), run `free-llm -f $path "<narrow question>"` (skill offload-free) '
        'and read only its answer; if a pattern suffices, grep it. Read it '
        'whole only if you must edit it or need exact text.';
  }
  return null;
}

/// Answers the hook call on [input]. The exit code is always 0: a hook that
/// fails would stop the read.
Future<int> runReadHook(
  Stream<List<int>> input, {
  Privacy? privacy,
  StringSink? out,
}) async {
  try {
    final payload = pythonJsonDecode(await utf8.decodeStream(input));
    final advice = await readAdvice(payload, privacy ?? Privacy());
    if (advice != null) {
      (out ?? stdout).writeln(
        pythonJsonEncode({
          'hookSpecificOutput': {
            'hookEventName': 'PreToolUse',
            'additionalContext': advice,
          },
        }),
      );
    }
  } on Exception {
    // No advice then.
  }
  return 0;
}

/// Exit code 0 if the files of the folder in [arguments] may go to the free
/// models, else 2 with the reason.
Future<int> runCheckDir(
  List<String> arguments, {
  Privacy? privacy,
  StringSink? err,
}) async {
  final folder = arguments.isEmpty ? '.' : arguments.first;
  final reason = await (privacy ?? Privacy()).fileRefusal(folder);
  if (reason == null) return 0;
  (err ?? stderr).writeln('refused: $reason');
  return 2;
}
