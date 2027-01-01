@TestOn('linux')
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:plain_docs/plain_docs.dart';
import 'package:plain_docs/src/extract.dart';
import 'package:plain_docs/src/glossary.dart';
import 'package:plain_docs/src/home.dart';
import 'package:plain_docs/src/parse.dart';
import 'package:plain_docs/src/rules.dart';
import 'package:test/test.dart';

const _bad = 'The boat was sold by the old man.\n';
const _good = 'The old man sold his small boat.\n';

void main() {
  final python =
      Platform.environment['PLAIN_DOCS_PYTHON'] ??
      '../plain_docs/.venv/bin/python';
  final skip = File(python).existsSync()
      ? null
      : 'plain_docs/install.sh has not run here';
  late Directory temp;
  late File doc;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('plain_docs');
    doc = File('${temp.path}/README.md');
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Future<(int, String, String)> check(
    List<String> args, {
    String? parser,
    String? event,
  }) async {
    final (out, err) = (StringBuffer(), StringBuffer());
    final environment = {
      ...Platform.environment,
      'PLAIN_DOCS_PYTHON': parser ?? python,
      'XDG_CACHE_HOME': '${temp.path}/cache',
    };
    final code = event == null
        ? await runPlainDocs(
            args,
            environment,
            out: out.writeln,
            err: err.writeln,
          )
        : await runHook(
            event,
            environment,
            rewake: args.isNotEmpty,
            out: out.writeln,
            err: err.writeln,
          );
    return (code, '$out', '$err');
  }

  test('a bad line fails, a good one passes', () async {
    doc.writeAsStringSync(_bad);
    final (code, out, _) = await check([doc.path]);
    expect(code, 1);
    expect(out, contains('README.md:1: [ 8] The boat was sold'));
    expect(out, contains('<- PASSIVE, SVO'));
    doc.writeAsStringSync(_good);
    expect((await check([doc.path])).$1, 0);
  }, skip: skip);

  test('what passed before needs no parser', () async {
    doc.writeAsStringSync(_good);
    expect((await check([doc.path])).$1, 0);
    // The version of the cache takes in the folder of the venv, so the parser
    // that is gone stands beside the real one.
    final gone = '${File(python).parent.path}/gone';
    final (code, out, err) = await check([doc.path], parser: gone);
    expect((code, err), (0, ''));
    expect(out, contains('1/1 units pass'));
  }, skip: skip);

  test('no parser is an error, not a pass', () async {
    doc.writeAsStringSync(_good);
    final (code, _, err) = await check([doc.path], parser: '/none/bin/python');
    expect(code, 1);
    expect(err, contains('plain-docs is not installed at /none/bin/python'));
    expect(err, contains('install.sh'));
  });

  test('a parser that breaks is an error, not a pass', () async {
    doc.writeAsStringSync(_good);
    for (final parser in ['/bin/false', '/bin/true']) {
      final (code, _, err) = await check([doc.path], parser: parser);
      expect(code, 1);
      expect(err, contains('the parser failed'));
    }
  });

  test('a broken repo config is an error that names it', () async {
    doc.writeAsStringSync(_good);
    File('${temp.path}/.plain-docs.yaml').writeAsStringSync('terms: [');
    final (code, _, err) = await check([doc.path]);
    expect(code, 1);
    expect(err, contains('.plain-docs.yaml'));
  });

  test('bad flags are exit code 2', () async {
    for (final args in [
      ['--staged', '--changed'], ['--lang', 'de'], ['--lang'], ['--what'], //
    ]) {
      expect((await check(args)).$1, 2, reason: '$args');
    }
    expect((await check(['--help'])).$1, 0);
  });

  test('the hook blocks, or wakes the session', () async {
    Process.runSync('git', ['init', '-q', temp.path]);
    doc.writeAsStringSync(_bad);
    final event = jsonEncode({
      'tool_name': 'Write',
      'tool_input': {'file_path': doc.path},
    });
    final (code, out, _) = await check([], event: event);
    expect(code, 0);
    expect((jsonDecode(out) as Map)['decision'], 'block');
    final (woken, _, err) = await check(['--rewake'], event: event);
    expect(woken, 2);
    expect(err, contains('break the plain rules'));
    expect(await check([], event: 'no json'), (0, '', ''));
  }, skip: skip);

  test('each definition in the glossaries follows the rules', () async {
    final home = Home({'PLAIN_DOCS_PYTHON': python});
    final parser = Parser(home);
    final all = {
      for (final lang in ['en', 'pl']) lang: Glossary.builtin(home, lang),
    };
    for (final MapEntry(key: lang, value: glossary) in all.entries) {
      final verdicts = await Rules(home, parser, all).check([
        for (final sense in glossary.senses.values) cleanInline(sense),
      ], lang);
      expect(verdicts, isNotEmpty);
      final words = glossary.senses.keys.toList();
      expect([
        for (final (index, verdict) in verdicts.indexed)
          if (verdict.broken(label: false) case final broken
              when broken.isNotEmpty)
            '$lang ${words[index]}: $broken',
      ], isEmpty);
    }
    await parser.close();
  }, skip: skip);
}
