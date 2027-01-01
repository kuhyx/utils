import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:python_compat/python_compat.dart';

/// The app may not be published; the message says why.
class Refused implements Exception {
  /// Creates the refusal.
  const Refused(this.message);

  /// Why.
  final String message;

  @override
  String toString() => message;
}

/// `path.is_file()`: links are followed.
bool isFile(PythonPath path) => FileSystemEntity.isFileSync(path.text);

/// Everything below [root], in the order of Python's `sorted`. Links are in
/// it, what is behind them is not.
List<PythonPath> below(PythonPath root) {
  final folder = Directory(root.text);
  if (!folder.existsSync()) return [];
  return [
    for (final entry in folder.listSync(recursive: true, followLinks: false))
      PythonPath(entry.path),
  ]..sort((a, b) => a.compareTo(b));
}

/// The pages below [root]. One that is a link is left out: to write it would
/// change what it points at, and the scan refuses it.
List<PythonPath> pagesBelow(PythonPath root) => [
  for (final path in below(root))
    if (path.name.endsWith('.html') &&
        FileSystemEntity.typeSync(path.text, followLinks: false) ==
            FileSystemEntityType.file)
      path,
];

/// The text of a file of the build. Throws [Refused] if it is not UTF-8.
String needText(PythonPath path) =>
    pythonReadText(path.text) ??
    (throw Refused('${path.text} is not a readable UTF-8 file'));

/// Writes [text] to [path].
void writeText(PythonPath path, String text) =>
    File(path.text).writeAsStringSync(text);

/// Puts a file with [bytes] at [path] in one step, so nobody reads half of it.
void replaceFile(PythonPath path, List<int> bytes) {
  final part = '${path.parent.text}/.${path.name}.$pid.part';
  (File(part)..writeAsBytesSync(bytes)).renameSync(path.text);
}

/// What a server said: the body and its headers.
typedef Answer = ({List<int> body, HttpHeaders headers});

/// Asks for [url] and gives the answer to [take]. Anything but a good answer is
/// a [Refused].
Future<T> _fetch<T>(
  String url,
  Duration patience,
  Future<T> Function(HttpClientResponse reply) take,
) async {
  final client = HttpClient()..connectionTimeout = patience;
  try {
    final request = await client.getUrl(Uri.parse(url));
    final reply = await request.close().timeout(patience);
    if (reply.statusCode != 200) {
      throw Refused('$url answers ${reply.statusCode}');
    }
    return await take(reply);
  } on IOException catch (error) {
    throw Refused('$url cannot be read: $error');
  } on TimeoutException {
    throw Refused('$url gives no answer in ${patience.inSeconds}s');
  } finally {
    client.close(force: true);
  }
}

/// What [url] answers, with the headers.
Future<Answer> answerOf(
  String url, {
  Duration patience = const Duration(seconds: 60),
}) => _fetch(url, patience, (reply) async {
  final bytes = BytesBuilder(copy: false);
  await reply.timeout(patience).forEach(bytes.add);
  return (body: bytes.takeBytes(), headers: reply.headers);
});

/// What [url] answers.
Future<List<int>> download(String url) async => (await answerOf(url)).body;

/// Writes what [url] answers to [path] as it comes: it may be large.
Future<void> downloadTo(String url, PythonPath path) {
  const patience = Duration(seconds: 60);
  return _fetch(
    url,
    patience,
    (reply) => reply.timeout(patience).pipe(File(path.text).openWrite()),
  );
}

/// Copies what is in the folder [from] to [to], which must not be there, with
/// its times. With [follow] a link becomes what it points at.
Future<void> copyTree(
  PythonPath from,
  PythonPath to, {
  bool follow = false,
}) async {
  Directory(to.text).createSync(recursive: true);
  final done = await Process.run('cp', [
    '-a${follow ? 'L' : ''}',
    '--',
    '${from.text}/.',
    to.text,
  ]);
  if (done.exitCode != 0) throw Refused('copy failed: ${done.stderr}');
}

/// Deletes the folder [path] and all in it, if it is there.
void dropTree(PythonPath path) {
  final folder = Directory(path.text);
  if (folder.existsSync()) folder.deleteSync(recursive: true);
}

final Set<PythonPath> _scratch = {};

/// Runs [body] with an empty folder that goes when it ends.
Future<T> withScratch<T>(
  String prefix,
  Future<T> Function(PythonPath folder) body, {
  PythonPath? within,
}) async {
  final parent = within == null ? Directory.systemTemp : Directory(within.text);
  final folder = PythonPath(parent.createTempSync(prefix).path);
  _scratch.add(folder);
  try {
    return await body(folder);
  } finally {
    _scratch.remove(folder);
    dropTree(folder);
  }
}

/// Deletes the folders of [withScratch], for a program that is told to stop:
/// `/tmp` is memory, and a build there can be large.
void dropScratch() => [..._scratch].forEach(dropTree);
