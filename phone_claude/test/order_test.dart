import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:phone_claude/phone_claude.dart';
import 'package:phone_claude/testing.dart';

class Unreachable implements Exception {}

void main() {
  late FakePhoneClaude phone;
  setUp(() => PhoneClaude.instance = phone = FakePhoneClaude());

  Future<Answered<String>> run(
    Future<String> Function() desktop, {
    Future<bool> Function()? withdraw,
    Duration? patience,
  }) => askInOrder<String>(
    desktop: desktop,
    phone: PhoneAsk(prompt: 'p'),
    read: (answer) => answer.text,
    unreachable: (error) => error is Unreachable,
    withdraw: withdraw,
    patience: patience,
  );

  test('the desktop answers first', () async {
    final answered = await run(() async => 'pc');
    expect((answered.value, answered.by), ('pc', AnsweredBy.desktop));
    expect(phone.asks, isEmpty);
  });

  test('an unreachable desktop goes to the phone', () async {
    final answered = await run(() async => throw Unreachable());
    expect(answered.value, 'fake answer');
    expect(answered.by, AnsweredBy.phoneClaude);
    expect(answered.answer, isNotNull);
  });

  test('a desktop that throws at once goes to the phone too', () async {
    final answered = await run(() => throw Unreachable());
    expect(answered.by, AnsweredBy.phoneClaude);
  });

  test('another error comes through', () async {
    await expectLater(
      run(() async => throw const FormatException()),
      throwsFormatException,
    );
    expect(phone.asks, isEmpty);
  });

  test('a phone that cannot answer leaves the desktop error', () async {
    phone.statusValue = const PhoneStatus(claude: 'not_logged_in');
    var withdrawn = 0;
    Future<bool> withdraw() async {
      withdrawn++;
      return true;
    }

    await expectLater(
      run(() async => throw Unreachable(), withdraw: withdraw),
      throwsA(isA<Unreachable>()),
    );
    phone.error = const PhoneClaudeException('not_installed');
    await expectLater(
      run(() async => throw Unreachable(), withdraw: withdraw),
      throwsA(isA<Unreachable>()),
    );
    expect(withdrawn, 0);
    expect(phone.asks, isEmpty);
  });

  test('patience withdraws the queued request, then asks', () async {
    final pc = Completer<String>();
    final answered = await run(
      () => pc.future,
      withdraw: () async => true,
      patience: Duration.zero,
    );
    expect(answered.by, AnsweredBy.phoneClaude);
    pc.completeError(Unreachable());
  });

  test('a request that cannot be withdrawn is waited for', () async {
    for (final withdraw in <Future<bool> Function()>[
      () async => false,
      () async => throw Unreachable(),
    ]) {
      final pc = Completer<String>();
      final answered = run(
        () => pc.future,
        withdraw: withdraw,
        patience: Duration.zero,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      pc.complete('pc');
      expect((await answered).by, AnsweredBy.desktop);
    }
    expect(phone.asks, isEmpty);
  });

  test('without withdraw, patience is not used', () async {
    final answered = await run(
      () => Future.delayed(const Duration(milliseconds: 10), () => 'pc'),
      patience: Duration.zero,
    );
    expect(answered.by, AnsweredBy.desktop);
  });

  test('the fake withdraws a request of an earlier run', () async {
    final phone = FakePhoneClaude()..running.add('01OLD');
    phone.cancelConfirmed = false;
    expect(await phone.cancel('01OLD'), isFalse);
    expect(phone.running, ['01OLD']);
    phone.cancelConfirmed = true;
    expect(await phone.cancel('01OLD'), isTrue);
    expect(phone.running, isEmpty);
  });

  test('the fake records, fails and cancels', () async {
    final never = Completer<PhoneAnswer>();
    phone.onAsk = (_) => never.future;
    final ask = PhoneAsk(prompt: 'p');
    final answer = expectLater(
      phone.ask(ask),
      throwsA(isA<PhoneClaudeException>()),
    );
    await phone.cancel(ask.id);
    await answer;
    expect(phone.cancelled, [ask.id]);
    expect((await phone.backend('tutor')).port, 8778);
    phone.onAsk = (_) => throw const PhoneClaudeException('offline');
    await expectLater(
      phone.ask(PhoneAsk(prompt: 'p')),
      throwsA(isA<PhoneClaudeException>()),
    );
    phone.error = const PhoneClaudeException('offline');
    await expectLater(phone.ask(ask), throwsA(isA<PhoneClaudeException>()));
    await expectLater(phone.backend('x'), throwsA(isA<PhoneClaudeException>()));
  });
}
