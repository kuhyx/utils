/// Starts a real headless Chromium.
@TestOn('linux')
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:chromium/chromium.dart';
import 'package:test/test.dart';

Set<String> profiles() => {
  for (final entry in Directory.systemTemp.listSync())
    if (entry.path.contains('/chromium-')) entry.path,
};

void main() {
  test('a page runs code, tells its events, and nothing is left', () async {
    final before = profiles();
    final browser = await Chromium.start();
    final page = await browser.newPage();
    final said = page.events
        .where((event) => event.method == 'Runtime.consoleAPICalled')
        .first;
    await page.call('Runtime.enable');
    expect(await page.evaluate('Promise.resolve(6 * 7)'), 42);
    await page.evaluate('console.error("hm")');
    expect((await said).params['type'], 'error');
    await expectLater(
      page.evaluate('nothing()'),
      throwsA(
        isA<CdpError>().having(
          (e) => e.message,
          'message',
          contains('nothing'),
        ),
      ),
    );
    await expectLater(
      page.call('No.such'),
      throwsA(isA<CdpError>().having((e) => e.lost, 'lost', isFalse)),
    );
    await browser.stop();
    await expectLater(
      page.call('Runtime.enable'),
      throwsA(isA<CdpError>().having((e) => e.lost, 'lost', isTrue)),
    );
    expect(profiles().difference(before), isEmpty);
  });

  test(
    'a program that is no browser is an error, and leaves nothing',
    () async {
      final before = profiles();
      await expectLater(
        Chromium.start(executable: '/usr/bin/false'),
        throwsA(isA<CdpError>()),
      );
      expect(profiles().difference(before), isEmpty);
    },
  );
}
