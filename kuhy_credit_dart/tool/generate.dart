/// Writes, or checks, the generated credit data of every stack.
///
///     dart run tool/generate.dart            # rewrites all stacks
///     dart run tool/generate.dart --check    # code 1; names drifted stacks
///
/// Reads `kuhy_credit/credit.json`, the M1 art and tokens.css. The paths in
/// credit.json start at the repo root, the parent of the credit directory.
library;

import 'dart:io';

import 'package:args/args.dart';
import 'package:python_compat/python_compat.dart';

import 'src/emit.dart' as emit;
import 'src/logo.dart';
import 'src/tokens.dart';

/// Each stack: its file, from the credit directory, and what writes it.
const stacks = <String, (String, String Function(emit.Credit))>{
  'python': ('kuhy_credit/_data.py', emit.python),
  'web': ('web/src/credit-data.js', emit.web),
  'flutter': ('flutter/lib/src/credit_data.g.dart', emit.flutter),
  'godot': ('godot/addons/kuhy_credit/credit_data.gd', emit.godot),
  'terminal': ('terminal/kuhy-credit.sh', emit.terminal),
  'latex': ('latex/kuhy-credit.sty', emit.latex),
  'dart': ('../kuhy_credit_dart/lib/src/credit_data.g.dart', emit.dart),
};

/// Reads text as Python does: every line end becomes `\n`.
String _read(File file) =>
    file.readAsStringSync().replaceAll(RegExp(r'\r\n?'), '\n');

emit.Credit _load(String creditDir) {
  final data = pythonJsonDecode(_read(File('$creditDir/credit.json')));
  String field(String name) => switch (data) {
    final Map<String, Object?> map when map[name] is String =>
      map[name]! as String,
    _ => throw FormatException('credit.json has no text "$name"'),
  };
  final svg = _read(File('$creditDir/../${field('logo')}'));
  return (
    url: field('url'),
    text: field('text'),
    svg: svg,
    logo: parseLogo(svg),
    tokens: parseTokens(_read(File('$creditDir/../${field('tokens')}'))),
  );
}

/// What each stack's file must hold.
Map<String, String> render(String creditDir) {
  final credit = _load(creditDir);
  return {
    for (final MapEntry(key: stack, value: (_, write)) in stacks.entries)
      stack: write(credit),
  };
}

/// The stacks whose file is missing or differs from [render].
List<String> drift(String creditDir) => [
  for (final MapEntry(key: stack, value: text) in render(creditDir).entries)
    if (File('$creditDir/${stacks[stack]!.$1}') case final file
        when !file.existsSync() || _read(file) != text)
      stack,
];

/// Rewrites the file of every stack.
void write(String creditDir) {
  // All of it renders before the first file changes.
  for (final MapEntry(key: stack, value: text) in render(creditDir).entries) {
    final file = File('$creditDir/${stacks[stack]!.$1}');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(text);
    if (stack == 'terminal') {
      final result = Process.runSync('chmod', ['755', file.path]);
      if (result.exitCode != 0) {
        throw FileSystemException('chmod: ${result.stderr}', file.path);
      }
    }
  }
}

/// Runs the command; returns the exit code.
int run(List<String> args, {required void Function(String line) say}) {
  final parser = ArgParser()
    ..addFlag('check', negatable: false, help: 'Fail on drift, write nothing.')
    ..addOption('dir', help: 'The kuhy_credit directory.')
    ..addFlag('help', abbr: 'h', negatable: false);
  final ArgResults options;
  try {
    options = parser.parse(args);
    if (options.rest.isNotEmpty) {
      throw FormatException('unknown argument ${options.rest.first}');
    }
  } on FormatException catch (error) {
    say('${error.message}\n${parser.usage}');
    return 2;
  }
  if (options.flag('help')) {
    say(parser.usage);
    return 0;
  }
  final dir =
      options.option('dir') ??
      Platform.script.resolve('../../kuhy_credit').toFilePath();
  try {
    if (!options.flag('check')) {
      write(dir);
      say('wrote ${stacks.length} stacks');
      return 0;
    }
    final found = drift(dir);
    for (final stack in found) {
      say(
        'drift: $stack (${stacks[stack]!.$1}) differs from '
        'credit.json/logo/tokens',
      );
    }
    if (found.isNotEmpty) {
      say('fix: dart run tool/generate.dart (from kuhy_credit_dart/)');
      return 1;
    }
    say('all ${stacks.length} stacks in sync');
    return 0;
  } on Exception catch (error) {
    say('error: $error');
    return 1;
  }
}

void main(List<String> args) => exitCode = run(args, say: stdout.writeln);
