@TestOn('linux')
library;

import 'dart:io';

import 'package:kuhy_credit_dart/kuhy_credit_dart.dart';
import 'package:test/test.dart';

void main() {
  test('the line is the text, then the URL', () {
    expect(creditLine(), 'Created by kuhy https://kuhy.duckdns.org');
    expect(
      (creditText, creditUrl),
      ('Created by kuhy', 'https://kuhy.duckdns.org'),
    );
  });

  test('the command prints what the shell helper prints', () async {
    final dart = await Process.run(Platform.resolvedExecutable, [
      'bin/kuhy_credit.dart',
    ]);
    final shell = await Process.run(
      '../kuhy_credit/terminal/kuhy-credit.sh',
      [],
    );
    expect(dart.stdout, '${creditLine()}\n');
    expect(dart.stdout, shell.stdout);
  });
}
