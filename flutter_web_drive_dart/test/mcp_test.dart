/// Gives the same messages to both MCP servers, and compares the answers.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_web_drive/flutter_web_drive.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import 'support.dart';

Json _call(String tool, [Json? arguments]) => {
  'method': 'tools/call',
  'params': {'name': tool, 'arguments': ?arguments},
};

final List<Json> _asks = [
  {
    'method': 'initialize',
    'params': {
      'protocolVersion': '2025-06-18',
      'capabilities': <String, Object?>{},
      'clientInfo': {'name': 'x', 'version': '1'},
    },
  },
  {'method': 'tools/list'},
  {'method': 'ping'},
  {'method': 'resources/list'},
  {'method': 'resources/templates/list'},
  {'method': 'prompts/list'},
  {'method': 'no/such'},
  _call('nope', {}),
  _call('tree'),
  _call('tree', {'filt': 'sa', 'show_all': 'yes'}),
  _call('tree', {'row': 'Save', 'app': 'app'}),
  _call('tree', {'app': 'other'}),
  _call('tap', {}),
  _call('tap', {'label': 5, 'contains': 'x'}),
  _call('tap', {'label': 'Save'}),
  _call('tap', {'label': 'av', 'contains': true}),
  _call('tap', {'label': 'none'}),
  _call('tap_xy', {'x': '1.5', 'y': 2}),
  _call('tap_xy', {'x': null}),
  _call('text', {'value': 'żółw'}),
  _call('text', {'value': null}),
  _call('text', {'from_file': 'SECRET', 'value': 'not this'}),
  _call('key', {'name': 'Enter'}),
  _call('key', {'name': 'F13'}),
  _call('scroll', {'dx': '1', 'dy': 2}),
  _call('scroll', {'dx': 0, 'dy': -300, 'at_x': 5, 'at_y': 6.5}),
  _call('scroll', {'dx': 0, 'dy': 1, 'at_x': 5}),
  _call('wait', {'label': 'Save', 'flag': 'current', 'zzz': 1}),
  _call('wait', {'label': 'Save', 'gone': true, 'timeout': 0}),
  _call('wait', {'label': 'Save', 'row': 'none', 'timeout': 0}),
  _call('wait', {'label': 'x', 'timeout': 99}),
  _call('shot', {'out': 'OUT/a.png', 'min_colours': 1.0}),
  _call('shot', {'min_colours': 1.5}),
  _call('shot', {'out': 'OUT/a.png', 'min_colours': 9999}),
  _call('eval_js', {'expr': 'list'}),
  _call('eval_js', {}),
  _call('console', {'limit': '5', 'warnings': 1}),
  _call('console', {'fail_on_error': true}),
  _call('stop', {'app': 'none'}),
];

/// The answer without what differs on purpose: pydantic's words about the
/// kind of a mistake, and the stamp of a picture.
Object? _plain(Object? value) => switch (value) {
  String() =>
    value
        .replaceAll(RegExp(r'\d{8}-\d{6}-\d{3}'), 'STAMP')
        .replaceAll(RegExp(', unable to (parse|interpret) [a-z ]+'), '')
        .replaceAll(RegExp(', got a number with a fractional part'), '')
        .replaceAll(RegExp(r' ?\[type=.*\]'), '')
        .replaceAll(RegExp(r'\n *For further information.*'), ''),
  List() => [for (final item in value) _plain(item)],
  Map() => {for (final key in value.keys) key: _plain(value[key])},
  _ => value,
};

void main() {
  late Directory temp;
  late FakeBrowser browser;
  late Map<String, String> environment;

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('fwd-mcp-');
    File('${temp.path}/secret').writeAsStringSync('hunter2\n');
    browser = await FakeBrowser.start()
      ..nodes = [
        node(1, label: 'Save', role: 'button', tappable: true),
        node(2, label: 'a\nSave', flags: ['current'], at: [0, 50, 9, 9]),
      ]
      ..values = {
        'list': {
          'result': {
            'value': ['ż', 1.5, null],
          },
        },
      }
      ..events = {
        'Log.enable': [
          {
            'method': 'Log.entryAdded',
            'params': {
              'entry': {'level': 'error', 'text': '404'},
            },
          },
        ],
      };
    for (final app in ['app', 'default']) {
      Directory('${temp.path}/art/$app').createSync(recursive: true);
      File('${temp.path}/art/$app/state.json').writeAsStringSync(
        jsonEncode({
          'unit': 'u',
          'cdp_port': browser.port,
          'url': 'x',
          'profile': 'p', //
        }),
      );
    }
    // `stop` must not reach the real systemd.
    Directory('${temp.path}/bin').createSync();
    File('${temp.path}/bin/systemctl').writeAsStringSync('#!/bin/sh\n');
    await Process.run('chmod', ['+x', '${temp.path}/bin/systemctl']);
    environment = {
      'FWD_ARTEFACTS': '${temp.path}/art',
      'PATH': '${temp.path}/bin:/usr/bin',
      'UTILS_GATE': 'python',
    };
  });
  tearDown(() async {
    await browser.stop();
    temp.deleteSync(recursive: true);
  });

  /// Asks one after the other, and gives the answers with what each of them
  /// made the browser do.
  Future<List<Object?>> talk(List<String> command) async {
    browser.asked.clear();
    final server = await Process.start(
      command.first,
      command.sublist(1),
      environment: {
        ...environment,
        'PYTHONPATH': Directory.current.parent.path,
      },
    );
    unawaited(server.stderr.drain<void>());
    final lines = StreamIterator(
      server.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    final heard = <Object?>[];
    for (final (id, ask) in _asks.indexed) {
      final text = jsonEncode({
        'jsonrpc': '2.0',
        'id': id.isEven ? id : 'id $id',
        ...ask,
      }).replaceAll('OUT', temp.path).replaceAll('SECRET', _secret(temp));
      server.stdin.writeln(text);
      expect(await lines.moveNext(), isTrue, reason: text);
      heard.add([
        ask,
        _plain(jsonDecode(lines.current)),
        jsonDecode(jsonEncode(browser.asked)),
      ]);
      browser.asked.clear();
      if (id == 0) {
        server.stdin.writeln(
          jsonEncode({'jsonrpc': '2.0', 'method': 'notifications/initialized'}),
        );
      }
    }
    await server.stdin.close();
    expect(await server.exitCode, 0);
    return heard;
  }

  test('both servers answer the same', () async {
    final exe = '${temp.path}/fwd';
    await compileTo(exe);
    final python = await talk([
      '/usr/bin/python3', '-m', 'flutter_web_drive.mcp_server', //
    ]);
    final dart = await talk([exe, 'mcp']);
    for (final (at, answer) in python.indexed) {
      expect(dart[at], answer);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  Future<List<Json>> serve(List<String> lines) async {
    final heard = <Json>[];
    await serveMcp(
      Stream.value(utf8.encode(lines.join('\n'))),
      (line) => heard.add(jsonDecode(line) as Json),
      driverOf: (app) => Driver(app, root: PythonPath('${temp.path}/art')),
    );
    return heard;
  }

  String ask(int id, Json what) =>
      jsonEncode({'jsonrpc': '2.0', 'id': id, ...what});

  test('tools run in the order of the calls, a ping does not wait', () async {
    final heard = await serve([
      ask(1, _call('tap', {'label': 'Save'})),
      ask(2, _call('text', {'value': 'x'})),
      ask(3, {'method': 'ping'}),
    ]);
    expect([for (final answer in heard) answer['id']], [3, 1, 2]);
    expect(
      [
        for (final command in browser.asked)
          if ('${command['method']}'.startsWith('Input')) command['method'],
      ],
      [
        ...List.filled(3, 'Input.dispatchMouseEvent'),
        'Input.insertText', //
      ],
    );
  });

  test('a cancelled call never runs', () async {
    final heard = await serve([
      ask(1, _call('tree')),
      ask(2, _call('tap', {'label': 'Save'})),
      jsonEncode({
        'jsonrpc': '2.0',
        'method': 'notifications/cancelled',
        'params': {'requestId': 2},
      }),
    ]);
    expect([for (final answer in heard) answer['id']], [1]);
    expect(
      browser.asked.where((ask) => '${ask['method']}'.startsWith('Input')),
      isEmpty,
    );
  });

  test('broken lines get an error and the server goes on', () async {
    final heard = await serve([
      '{', '', '[]', ask(4, {'method': 'ping'}), //
    ]);
    expect(
      [for (final answer in heard) (answer['error'] as Map?)?['code']],
      [-32700, -32600, null],
    );
  });
}

String _secret(Directory temp) => '${temp.path}/secret';
