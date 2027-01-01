/// The whole way with a real headless Chromium, which stands on no unit here:
/// a `systemd-run` of our own only starts the program.
@TestOn('linux')
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'support.dart';

/// What Flutter makes: a button that turns the semantics on, then a node per
/// widget.
const String _page = '''
<!doctype html><title>app</title><body style="margin:0;background:#fff">
<flutter-view></flutter-view>
<div style="position:absolute;top:300px;width:600px;height:300px;
 background:linear-gradient(90deg,red,blue)"></div>
<flt-semantics-placeholder style="position:absolute;width:1px;height:1px">
</flt-semantics-placeholder>
<script>
const box = 'position:absolute;left:20px;width:200px;height:40px;';
document.querySelector('flt-semantics-placeholder').onclick = () => {
  document.body.insertAdjacentHTML('beforeend',
    '<flt-semantics id="flt-semantic-node-1" role="button" flt-tappable ' +
    'aria-label="Save" style="' + box + 'top:20px"></flt-semantics>' +
    '<flt-semantics id="flt-semantic-node-2" style="' + box + 'top:80px">' +
    '<input aria-label="Name"></flt-semantics>');
  document.getElementById('flt-semantic-node-1').onclick =
    () => setTimeout(() => console.error('saved'), 300);
};
</script>
''';

void main() {
  late Directory temp;
  late HttpServer server;
  late int port;

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('fwd-browser-');
    await compileTo('${temp.path}/fwd');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
      ..listen((request) async {
        request.response
          ..headers.contentType = ContentType.html
          ..write(_page);
        await request.response.close();
      });
    final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    port = free.port;
    await free.close();
    Directory('${temp.path}/bin').createSync();
    const programs = {
      'systemctl':
          '#!/bin/sh\n'
          'case "\$*" in\n'
          '  *is-active*) exit 3;;\n'
          '  "--user stop "*) kill "\$(cat "\$PID")";;\n'
          'esac\n',
      'systemd-run':
          '#!/bin/sh\n'
          'while [ "\$1" != -p ]; do shift; done; shift 2\n'
          'unset DISPLAY WAYLAND_DISPLAY\n'
          '"\$@" >/dev/null 2>&1 &\n'
          'echo \$! >"\$PID"\n',
    };
    for (final MapEntry(key: name, value: text) in programs.entries) {
      File('${temp.path}/bin/$name').writeAsStringSync(text);
      await Process.run('chmod', ['+x', '${temp.path}/bin/$name']);
    }
  });
  tearDown(() async {
    await server.close(force: true);
    temp.deleteSync(recursive: true);
  });

  Future<(int, String)> drive(List<String> verb) async {
    final result = await Process.run(
      '${temp.path}/fwd',
      ['--app', 'page', ...verb],
      environment: {
        'FWD_ARTEFACTS': '${temp.path}/art',
        'PID': '${temp.path}/pid',
        'PATH': '${temp.path}/bin:/usr/bin',
      },
    );
    return (result.exitCode, '${result.stdout}${result.stderr}'.trim());
  }

  test('start, look, tap, type, read, stop', () async {
    final url = 'http://127.0.0.1:${server.port}/';
    final started = await drive([
      'start', '--url', url, '--profile', '${temp.path}/profile', //
      '--cdp-port', '$port',
    ]);
    try {
      expect(started.$2, startsWith('started fwd-page: $url on CDP $port, '));
      expect(started.$1, 0);

      final (_, tree) = await drive(['tree']);
      expect(tree, contains('button "Save" [tap] @20,20 200x40'));

      expect((await drive(['text', 'x'])).$1, 1);
      expect((await drive(['tap', 'Name'])).$1, 0);
      expect(await drive(['text', 'zażółć']), (0, 'inserted 6 characters'));
      final (_, value) = await drive([
        'eval', "document.querySelector('input').value", //
      ]);
      expect(jsonDecode(value), 'zażółć');

      expect((await drive(['tap', 'Save'])).$1, 0);
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(await drive(['console', '--fail-on-error']), (
        1,
        'flutter_web_drive: console failed: 1 console error(s):\n'
            'error: saved',
      ));

      final picture = '${temp.path}/a.png';
      final (code, shot) = await drive([
        'shot', picture, '--min-colours', '16', //
      ]);
      expect(shot, startsWith('$picture 1400x'));
      expect(code, 0);
      expect(File(picture).readAsBytesSync().sublist(1, 4), 'PNG'.codeUnits);

      final (late, why) = await drive(['wait', 'None', '--timeout', '0.5']);
      expect(late, 1);
      final seen = File(why.split('screenshot ').last);
      expect(seen.existsSync(), isTrue, reason: why);
    } finally {
      expect(await drive(['stop']), (0, 'stopped fwd-page'));
    }
    expect((await drive(['tree'])).$1, 3);
    // It still writes its profile for a moment.
    await Future<void>.delayed(const Duration(seconds: 2));
  });
}
