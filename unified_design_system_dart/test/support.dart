import 'dart:io';

/// The folder with the Python twins and the real sources.
final String design = Directory(
  '../unified-design-system',
).resolveSymbolicLinksSync();

/// What a program did.
typedef Outcome = (int code, String out, String err);

/// Runs the twin [script] of the folder [scripts], with `UTILS_GATE=python` so
/// that it does not start the Dart one. A copied script finds `dart_twin` here.
Future<Outcome> python(
  String script,
  List<String> words, {
  String? scripts,
}) async {
  final done = await Process.run(
    'python3',
    ['${scripts ?? '$design/scripts'}/$script.py', ...words],
    environment: {
      'UTILS_GATE': 'python',
      'PYTHONPATH': File(design).parent.path,
      'COLUMNS': '80',
      'PYTHONDONTWRITEBYTECODE': '1',
    },
  );
  return (done.exitCode, done.stdout as String, done.stderr as String);
}

/// Runs a port and keeps what it says.
Future<Outcome> dart(
  Future<int> Function(StringSink out, StringSink err) run,
) async {
  final (out, err) = (StringBuffer(), StringBuffer());
  return (await run(out, err), '$out', '$err');
}

/// Writes [text] to [path] and makes its folder.
void put(String path, String text) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync(text);
