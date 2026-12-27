import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_claude/phone_claude.dart';
import 'package:phone_claude/src/client.dart';

/// The plugin and the service behind it, in this process.
class Wire {
  Wire() {
    messenger.setMockMethodCallHandler(ChannelPhoneClaude.channel, (call) {
      final sent = (call.arguments as Map<Object?, Object?>)
          .cast<String, Object?>();
      calls.add(sent);
      final thrown = failure;
      if (thrown != null) throw thrown;
      onSend?.call(sent);
      return Future.value();
    });
  }

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <Map<String, Object?>>[];
  Exception? failure;
  void Function(Map<String, Object?> sent)? onSend;

  Future<void> reply(int what, String id, [Map<String, Object?>? rest]) =>
      messenger.handlePlatformMessage(
        ChannelPhoneClaude.channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('reply', {'what': what, 'id': id, ...?rest}),
        ),
        (_) {},
      );

  Future<void> body(int what, String id, Object json) =>
      reply(what, id, {'body': jsonEncode(json)});
}

Matcher code(String code) =>
    throwsA(isA<PhoneClaudeException>().having((e) => e.code, 'code', code));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Wire wire;
  late ChannelPhoneClaude claude;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    wire = Wire();
    claude = ChannelPhoneClaude(
      margin: const Duration(milliseconds: 50),
      queueWait: const Duration(milliseconds: 200),
      statusWait: const Duration(milliseconds: 50),
      backendWait: const Duration(milliseconds: 50),
    );
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('an ask sends the contract body and reads DONE', () async {
    final states = <String>[];
    final ask = PhoneAsk(
      prompt: 'p',
      system: 's',
      schema: {'type': 'object'},
      tools: ['Read'],
      local: const PhoneLocal(prompt: 'short'),
      files: [
        PhoneFile.bytes('a.png', Uint8List.fromList([1])),
        const PhoneFile.path('b.txt', '/x/b.txt'),
      ],
    );
    wire.onSend = (sent) async {
      await wire.body(10, ask.id, {'state': 'thinking', 'engine': 'claude'});
      await wire.body(11, ask.id, {
        'engine': 'local',
        'model': 'small',
        'text': 'hi',
        'data': {'a': 1},
      });
    };

    final answer = await claude.ask(ask, onState: (s) => states.add(s.state));

    expect(answer.text, 'hi');
    expect(answer.data, {'a': 1});
    expect(answer.by, AnsweredBy.phoneModel);
    expect(states, ['thinking']);
    final sent = wire.calls.single;
    expect(sent['what'], 1);
    expect(sent['id'], matches(r'^[0-9A-HJKMNP-TV-Z]{26}$'));
    expect(jsonDecode(sent['body']! as String), {
      'v': 1,
      'engine': 'auto',
      'model': 'sonnet',
      'effort': 'low',
      'system': 's',
      'prompt': 'p',
      'schema': {'type': 'object'},
      'tools': ['Read'],
      'timeout_s': 180,
      'local': {'system': '', 'prompt': 'short'},
    });
    expect((sent['files']! as List).length, 2);
  });

  test('FAILED carries code, detail and reset time', () async {
    wire.onSend = (sent) => wire.reply(12, sent['id']! as String, {
      'code': 'limit',
      'detail': 'later',
      'resetsAt': 1000,
    });

    await expectLater(
      claude.ask(PhoneAsk(prompt: 'p')),
      throwsA(
        isA<PhoneClaudeException>()
            .having((e) => e.code, 'code', 'limit')
            .having((e) => '$e', 'text', contains('later'))
            .having(
              (e) => e.resetsAt,
              'resetsAt',
              DateTime.fromMillisecondsSinceEpoch(1000000),
            ),
      ),
    );
  });

  test('a silent service times out and is told to cancel', () async {
    await expectLater(
      claude.ask(PhoneAsk(prompt: 'p', timeout: Duration.zero)),
      code('timeout'),
    );
    expect(wire.calls.map((c) => c['what']), [1, 2]);
  });

  test('a queued ask waits longer than its own timeout', () async {
    final ask = PhoneAsk(prompt: 'p', timeout: Duration.zero);
    final answer = claude.ask(ask);
    await wire.body(10, ask.id, {'state': 'queued'});
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await wire.body(11, ask.id, {'text': 'late'});

    expect((await answer).text, 'late');
  });

  test('the same id joins the running ask', () async {
    final ask = PhoneAsk(prompt: 'p');
    final first = claude.ask(ask);
    final second = claude.ask(ask);
    await wire.body(11, ask.id, {'text': 'once'});

    expect((await first).text, 'once');
    expect((await second).text, 'once');
    expect(wire.calls, hasLength(1));
  });

  test('cancel ends the ask and reaches the service', () async {
    final ask = PhoneAsk(prompt: 'p');
    final answer = expectLater(claude.ask(ask), code('cancelled'));
    expect(await claude.cancel(ask.id), isTrue);

    await answer;
    expect(wire.calls.map((c) => c['what']), [1, 2]);
  });

  test('cancel of an id this run never asked reaches the service', () async {
    // The app was killed; claude-phone still runs what it sent before.
    expect(await claude.cancel('01OLD'), isTrue);

    expect(wire.calls.single['what'], 2);
    expect(wire.calls.single['id'], '01OLD');
  });

  test('cancel says when the service did not get it', () async {
    wire.failure = PlatformException(code: 'disconnected');
    expect(await claude.cancel('x'), isFalse);
    wire.messenger.setMockMethodCallHandler(
      ChannelPhoneClaude.channel,
      (_) => Completer<Object?>().future,
    );
    expect(await claude.cancel('x'), isFalse);
  });

  test('with no claude-phone there is nothing to withdraw', () async {
    wire.messenger.setMockMethodCallHandler(ChannelPhoneClaude.channel, null);
    expect(await claude.cancel('x'), isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(await claude.cancel('x'), isTrue);
    expect(wire.calls, isEmpty);
  });

  test('status reads the phone', () async {
    wire.onSend = (sent) => wire.body(13, sent['id']! as String, {
      'claude': 'limit',
      'online': true,
      'local': 'downloading',
      'local_percent': 40,
      'local_model': 'm',
    });

    final status = await claude.status();

    expect(status.claude, 'limit');
    expect(status.localPercent, 40);
    expect(status.localModel, 'm');
    expect(status.canAnswer(), isFalse);
  });

  test('backend gives the address and the header', () async {
    wire.onSend = (sent) =>
        wire.body(11, sent['id']! as String, {'port': 8778, 'token': 't'});

    final backend = await claude.backend('tutor');

    expect('${backend.url}', 'http://127.0.0.1:8778');
    expect(backend.headers, {'Authorization': 'Bearer t'});
  });

  test('an unreadable reply and a bad backend reply fail', () async {
    wire.onSend = (sent) =>
        wire.reply(11, sent['id']! as String, {'body': 'nonsense'});
    await expectLater(claude.ask(PhoneAsk(prompt: 'p')), code('model_error'));
    wire.onSend = (sent) => wire.body(11, sent['id']! as String, {'port': 'x'});
    await expectLater(claude.backend('tutor'), code('model_error'));
  });

  test('a missing plugin is not_installed', () async {
    wire.messenger.setMockMethodCallHandler(ChannelPhoneClaude.channel, null);
    await expectLater(claude.status(), code('not_installed'));
  });

  test('a plugin error is bad_request', () async {
    wire.failure = PlatformException(code: 'x', message: 'no');
    await expectLater(claude.status(), code('bad_request'));
  });

  test('other platforms are not_installed and send nothing', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await expectLater(claude.ask(PhoneAsk(prompt: 'p')), code('not_installed'));
    expect(wire.calls, isEmpty);
  });
}
