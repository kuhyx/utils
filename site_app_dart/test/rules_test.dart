// The strings are code and bytes, where a blank would count.
// ignore_for_file: missing_whitespace_between_adjacent_strings

/// The rules of publishing, each on its own. They hold without the Python
/// twin.
@TestOn('linux')
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:python_compat/python_compat.dart';
import 'package:site_app/src/android.dart';
import 'package:site_app/src/build.dart';
import 'package:site_app/src/files.dart';
import 'package:site_app/src/fold.dart';
import 'package:site_app/src/fonts.dart';
import 'package:site_app/src/place.dart';
import 'package:site_app/src/publish.dart';
import 'package:site_app/src/pyodide.dart';
import 'package:site_app/src/reuse.dart';
import 'package:site_app/src/scan.dart';
import 'package:site_app/src/squeeze.dart';
import 'package:site_app/src/stage.dart';
import 'package:test/test.dart';

import 'support.dart';

const String _shim = '<script src="/apps/demo/_sandbox.js"></script>';

void main() {
  late PythonPath temp;
  late Place place;

  Place placeWith(Map<String, String> more) => Place({
    'HOME': '$temp/home',
    'PATH': Platform.environment['PATH']!,
    'SITE_APPS_DIR': '$temp/live',
    'SITE_APP_UTILS': Directory.current.parent.path,
    ...more,
  });

  setUp(() {
    temp = PythonPath(Directory.systemTemp.createTempSync('site-rules-').path);
    place = placeWith({});
  });
  tearDown(() => dropTree(temp));

  void put(String path, String text) => File('$temp/$path')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
  String read(String path) => File('$temp/$path').readAsStringSync();

  Matcher refuses(Object why) =>
      throwsA(isA<Refused>().having((refusal) => refusal.message, 'why', why));

  group('staging', () {
    Future<void> staged({String code = 'ok', List<String> allow = const []}) {
      put(
        'dist/index.html',
        "<html><head lang='x'><title>t</title></head></html>",
      );
      put('dist/app.js', code);
      Directory('$temp/out').createSync();
      return stage(
        place,
        temp / 'dist',
        appOf('demo', allow: allow),
        temp / 'out',
      );
    }

    test('the sandbox is the first thing in the head', () async {
      await staged();
      expect(read('out/demo/index.html'), contains("<head lang='x'>$_shim"));
      expect(read('out/demo/_sandbox.js'), isNotEmpty);
    });

    test('a page without an icon gets the one of the site', () async {
      put(
        'dist/own.html',
        '<head><link href="i.png" rel="shortcut icon"></head>',
      );
      await staged();
      const icon = '<link rel="icon" href="/logo/favicon.svg">';
      expect(read('out/demo/index.html'), contains(icon));
      expect(read('out/demo/own.html'), isNot(contains(icon)));
    });

    for (final text in [
      'https://todo.kuhy.duckdns.org/api',
      'http://192.168.1.43:8765',
      '/home/kuhy/x',
      'ghp_${'a' * 36}',
      'x.firebaseio.com',
      'kuhyx/syncs',
    ]) {
      test('"$text" stays at home', () async {
        await expectLater(
          staged(code: '"$text"'),
          refuses(contains('private strings')),
        );
      });
    }

    test(
      'allowed strings and public links pass',
      () => staged(
        code: 'https://kuhy.duckdns.org/ github.com/kuhyx/todo-app 192.168.0.1',
        allow: ['192.168.0.1'],
      ),
    );

    test(
      'a build without an index is refused',
      () => expectLater(
        stage(place, temp, appOf('demo'), temp / 'out'),
        refuses(startsWith('no index.html')),
      ),
    );
  });

  group('the scan', () {
    List<String> rules() => [
      for (final hit in scanTree(temp / 'f', const [])) hit.rule,
    ];

    test('sees a string across the border of a chunk', () {
      put('f/a', '${'.' * (chunkSize - 5)}/home/kuhy${'.' * 900}');
      expect(rules(), ['home path']);
    });

    test('wants a key after the header of a key', () {
      put(
        'f/a.wasm',
        '\x00-----BEGIN RSA PRIVATE KEY-----\x00-----BEGIN PRIVATE KEY-----'
            '\x00-----END PRIVATE KEY-----\x00',
      );
      expect(rules(), isEmpty);
      for (final gap in [
        '\n', r'\n', '" +\n "', //
        '\nProc-Type: 4,ENCRYPTED\nDEK-Info: AES-128-CBC,00FF\n\n',
      ]) {
        put('f/a.wasm', '-----BEGIN RSA PRIVATE KEY-----$gap${'MIIE' * 16}');
        expect(rules(), ['private key'], reason: gap);
      }
    });
  });

  group('the first answer', () {
    Future<String> folded(String page, Map<String, String> files) async {
      put('demo/_sandbox.js', '// why it exists\nwindow.boxed = 1;\n');
      put('demo/index.html', page);
      files.forEach((name, text) => put('demo/$name', text));
      await foldPages(temp / 'demo', 'demo');
      return read('demo/index.html');
    }

    test('holds styles, scripts and what they import, once', () async {
      final page = await folded(
        '<head>$_shim<link rel="stylesheet" media="print" href="a.css"></head>'
        '<body><script type="module" src="one.js"></script><p>x</p>'
        '<script type="module" src="/apps/demo/two.js"></script></body>',
        {
          'a.css': 'p { color: #ff0000; }',
          'one.js': 'import { n } from "./lib.js"; console.log("one", n);',
          'two.js': 'import { n } from "./lib.js"; console.log("two", n);',
          'lib.js': 'export const n = Math.random(); console.log("lib");',
        },
      );
      expect(page, isNot(contains('src=')));
      expect(page, isNot(contains('<link')));
      expect(page, contains('<style media="print">p{color:red}'));
      expect(page, isNot(contains('why it exists')));
      expect(page, contains('sourceURL=/apps/demo/_sandbox.js'));
      final order = [
        '<p>', '"lib"', '"one"', '"two"', //
      ].map(page.indexOf).toList();
      expect(order, [...order]..sort());
      expect('"lib"'.allMatches(page), hasLength(1));
    });

    test('code cannot close its own script', () async {
      final page = await folded(
        '<head>$_shim</head><script src="a.js"></script>',
        {'a.js': 'x = "</script><!--";'},
      );
      expect(page, contains(r'x = "<\/script><\!--";'));
    });

    test('a big script stays a link, and waits only if it can', () async {
      final random = Random(1);
      final noise = [
        for (var n = 0; n < 20000; n++)
          random.nextInt(1 << 30).toRadixString(36),
      ].join();
      final files = {'big.js': '"$noise"', 'a.css': 'p{color:red}'};
      const page =
          '<head>$_shim<link rel=stylesheet href=a.css>'
          '<script src="big.js"></script></head>';
      final quick = await folded(page, files);
      expect(quick, contains('<script defer src="big.js"></script>'));
      expect(quick, contains('<style>'));
      expect(
        await folded('$page<script>useBig()</script>', files),
        contains('<script src="big.js"></script>'),
      );
    });

    for (final (tag, name, text) in [
      (
        '<script type="module" src="sub/a.js"></script>',
        'sub/a.js',
        "new Worker(new URL('w.js', import.meta.url))",
      ),
      (
        '<link rel="stylesheet" href="sub/a.css">',
        'sub/a.css',
        'p { background: url(i.png) }',
      ),
      (
        '<script src="a.js"></script><script>1</script>',
        'a.js',
        'document.currentScript.dataset',
      ),
      (
        '<script type="module" src="a.js"></script>',
        'a.js',
        'import "./gone.js";',
      ),
      ('<script src="/apps/shared/a.js" async></script>', 'a.js', 'other()'),
      ('<script src="../a.js" async></script>', 'a.js', 'other()'),
    ]) {
      test('$tag with $text stays as it is', () async {
        final page = await folded('<head>$_shim</head>$tag', {name: text});
        expect(page, contains(tag));
      });
    }

    test('the base address counts', () async {
      put(
        'demo/404/index.html',
        '<head><base href="/apps/demo/"></head><script src="a.js"></script>',
      );
      await folded('<head></head>', {'a.js': 'go()'});
      expect(read('demo/404/index.html'), contains('<script>go()</script>'));
    });
  });

  test('packed copies are kept only where they are smaller', () async {
    put('s/big.js', 'let a = 1;\n' * 500);
    put('s/small.js', 'ok');
    final random = Random(1);
    File('$temp/s/noise.wasm').writeAsBytesSync(
      Uint8List.fromList([for (var n = 0; n < 4096; n++) random.nextInt(256)]),
    );
    await squeeze(temp / 's');
    expect(
      {for (final path in below(temp / 's')) path.name},
      {'big.js', 'big.js.gz', 'big.js.br', 'small.js', 'noise.wasm'},
    );
    expect(
      gzip.decode(File('$temp/s/big.js.gz').readAsBytesSync()),
      File('$temp/s/big.js').readAsBytesSync(),
    );
  });

  test('each font that a Flutter bundle names is fetched once', () async {
    put(
      'd/main.dart.js',
      'x="roboto/v32/KFO_a-1.woff2";y="notosans/v9/b.2.woff2";z="img/v2.png"',
    );
    put('d/main.dart.wasm', '\x00roboto/v32/KFO_a-1.woff2\x00');
    put('d/app.js', '"roboto/v32/other.woff2"');
    final asked = <String>[];
    Future<List<int>> get(String path) async {
      asked.add(path);
      return path.codeUnits;
    }

    expect(await mirrorFonts(temp / 'd', temp / 'fonts', get: get), 2);
    expect(asked..sort(), [
      'notosans/v9/b.2.woff2',
      'roboto/v32/KFO_a-1.woff2',
    ]);
    expect(read('fonts/roboto/v32/KFO_a-1.woff2'), 'roboto/v32/KFO_a-1.woff2');
    expect(await mirrorFonts(temp / 'd', temp / 'fonts', get: get), 0);
  });

  test('a change in the second of the commit builds again', () async {
    void git(List<String> arguments) {
      final done = Process.runSync('git', ['-C', '$temp/repo', ...arguments]);
      expect(done.exitCode, 0, reason: '${done.stderr}');
    }

    final then = DateTime.fromMillisecondsSinceEpoch(1000000000000);
    void write(String text) {
      put('repo/src.txt', text);
      File('$temp/repo/src.txt').setLastModifiedSync(then);
    }

    write('one');
    git(['init', '-q']);
    git(['config', 'core.trustctime', 'false']);
    git(['add', '-A']);
    File('$temp/repo/.git/index').setLastModifiedSync(then);
    final before = await buildKey(place, temp / 'repo', appOf('demo'));
    expect(before, isNotEmpty);
    // The same inode, size and time: only the content tells.
    write('two');
    final after = await buildKey(place, temp / 'repo', appOf('demo'));
    expect(after, isNot(before));
  });

  group('the build queue', () {
    test('only Flutter and Godot builds wait in it', () {
      put('a/package.json', '{}');
      put('b/app/pubspec.yaml', '');
      put('c/project.godot', '');
      put('d/x/y/pubspec.yaml', '');
      expect(
        [
          for (final name in ['a', 'b', 'c', 'd']) isHeavy(temp / name),
        ],
        [
          false, true, true, false, //
        ],
      );
    });

    test('has three places', () async {
      final done = Completer<void>();
      var inside = 0;
      const poll = Duration(milliseconds: 5);
      Future<void> body() {
        inside++;
        return done.future;
      }

      final builds = [
        for (var n = 0; n < 4; n++) withBuildSlot(place, body, poll: poll),
      ];
      await Future<void>.delayed(poll * 20);
      expect(inside, 3);
      done.complete();
      await Future.wait(builds);
      expect(inside, 4);
    });

    test('is not ours when the board has one', () {
      bool queues(String path) => boardQueues(placeWith({'PATH': path}));
      const shims = 'home/.cache/todoImplementer/shims';
      put('bin/flutter', '');
      put('$shims/flutter', '');
      expect(queues('$temp/$shims'), isFalse, reason: 'not executable');
      Process.runSync('chmod', [
        '+x', '$temp/bin/flutter', '$temp/$shims/flutter', //
      ]);
      expect(queues('$temp/$shims:$temp/bin'), isTrue);
      expect(queues('$temp/bin:$temp/$shims'), isFalse);
      expect(queues('/nowhere'), isFalse);
    });
  });

  test('the list is by title, and a tie keeps its order', () {
    final known = [
      {'name': 'b', 'title': 'Same'},
      {'name': 'a', 'title': 'same'},
      {'name': 'x', 'title': 'zebra'},
    ];
    expect(
      [
        for (final app in catalogWith(known, {'name': 'x', 'title': 'Ant'}))
          '${app['name']} ${app['title']}',
      ],
      ['x Ant', 'b Same', 'a same'],
    );
  });

  test('Pyodide is downloaded and unpacked once', () async {
    put('made/pyodide/pyodide.js', 'let a = 1;\n' * 500);
    final packed = Process.runSync('tar', [
      '-cjf', '$temp/p.tar.bz2', '-C', '$temp/made', 'pyodide', //
    ]);
    expect(packed.exitCode, 0, reason: '${packed.stderr}');
    var asked = 0;
    final server = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      asked++;
      if (!request.uri.path.contains('good')) request.response.statusCode = 404;
      await request.response.addStream(File('$temp/p.tar.bz2').openRead());
      await request.response.close();
    });
    String url(String version) => 'http://127.0.0.1:${server.port}/$version';
    Future<bool> install(String version) =>
        installPyodide(place, version, url: url);

    expect(await install('good1'), isTrue);
    expect(await install('good1'), isFalse);
    expect(asked, 1);
    expect(read('live/shared/pyodide/VERSION'), 'good1\n');
    expect(
      File('$temp/live/shared/pyodide/pyodide.js.br').existsSync(),
      isTrue,
    );
    await expectLater(install('gone'), refuses(contains('404')));
    expect(read('live/shared/pyodide/VERSION'), 'good1\n');
    expect(await install('good2'), isTrue);
    expect(
      [
        for (final entry in Directory('$temp/live/shared').listSync())
          entry.path,
      ],
      ['$temp/live/shared/pyodide'],
      reason: 'no temporary folder is left',
    );
  });

  group('the Android app', () {
    late AndroidPack pack;
    setUp(() {
      final app = appOf('my-demo', label: 'Demo');
      pack = AndroidPack(place, temp / 'repo', app, app.android!);
    });

    test('has a package name without a hyphen', () {
      expect(pack.package, 'com.kuhy.my_demo');
    });

    test('brings the Python packages it loads and no others', () {
      putPyodide(place.shared);
      List<String> files(String code) {
        put('root/a.js', code);
        return [for (final path in pack.pythonFiles(temp / 'root')) path.name];
      }

      const use = '"/apps/shared/pyodide/pyodide.mjs"; ';
      expect(files('loadPackage("numpy")'), isEmpty, reason: 'no Pyodide');
      expect(files('${use}loadPackage(["MicroPip"])').toSet(), {
        'pyodide.js', 'pyodide.mjs', 'pyodide.asm.wasm', 'python_stdlib.zip',
        'pyodide-lock.json', 'micropip.whl', 'packaging.whl', //
      });
      expect(
        () => files('${use}loadPackage("nothing")'),
        refuses(contains("'nothing', which Pyodide does not have")),
      );
    });

    test('says who draws an icon that is missing', () async {
      Directory('$temp/work').createSync();
      await expectLater(
        pack.resources(temp / 'work'),
        refuses(contains('python_pkg/app_icons')),
      );
    });
  });
}
