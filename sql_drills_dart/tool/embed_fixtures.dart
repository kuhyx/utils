import 'dart:convert';
import 'dart:io';

/// Where the drills are as files.
const String fixturesFolder = '../sql_drills/sql_drills/fixtures';
const String _target = 'lib/src/fixtures.g.dart';

/// The names of the built-in drills, in order.
List<String> fixtureNames() => [
  for (final folder in Directory(fixturesFolder).listSync())
    if (folder is Directory) folder.uri.pathSegments.reversed.elementAt(1),
]..sort();

/// The files of every built-in drill, by the name of its folder.
Map<String, Map<String, String>> fixtureFiles() => {
  for (final name in fixtureNames())
    name: {
      for (final file
          in Directory(
              '$fixturesFolder/$name',
            ).listSync().whereType<File>().toList()
            ..sort((a, b) => a.path.compareTo(b.path)))
        file.uri.pathSegments.last: file.readAsStringSync(),
    },
};

String _source() {
  final out = StringBuffer('''
// GENERATED CODE - DO NOT MODIFY BY HAND (by tool/embed_fixtures.dart).
// ignore_for_file: type=lint

/// The files of each built-in drill, by the name of its folder.
const Map<String, Map<String, String>> fixtures = {
''');
  for (final MapEntry(key: name, value: files) in fixtureFiles().entries) {
    out.writeln('  ${_literal(name)}: {');
    for (final MapEntry(key: file, value: text) in files.entries) {
      out.writeln('    ${_literal(file)}: ${_literal(text)},');
    }
    out.writeln('  },');
  }
  out.writeln('};');
  return '$out';
}

String _literal(String text) => jsonEncode(text).replaceAll(r'$', r'\$');

/// Puts the built-in drills into the library, so that a compiled program has
/// them without a folder next to it.
void embedFixtures() {
  File(_target).writeAsStringSync(_source());
  Process.runSync('dart', ['format', _target]);
}

void main() => embedFixtures();
