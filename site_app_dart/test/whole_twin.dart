/// Publishes the same random repos with both whole programs, each in a world
/// of its own: same words, same exit codes, same site, same catalog, same
/// calls of the store and of the SDK tools.
library;

import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:site_app/src/headers.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Every outside tool that must not be the real one: the browser check, the
/// Android SDK and the store. It writes down how it was called.
const String _tool = r'''
#!/bin/bash
me=$(basename "$0")
echo "$me $* ${SITE_KS:+ks=$SITE_KS key=$SITE_KEY}" >>"$CALLS"
after() { while (($# > 1)); do [[ $1 == "$WANT" ]] && { echo "$2"; return; }; shift; done; }
case $me in
uv)
  name=$(WANT=--name after "$@"); shots=$(WANT=--shots after "$@")
  page=$(curl -s "$5") || exit 9
  [[ $page == *BROKEN* ]] && { echo '{"desktop": {"problems": ["żle"]}}'; echo more >&2; exit 1; }
  mkdir -p "$shots"; echo "card $name" >"$shots/$name-card.webp"
  echo '{"desktop": {"problems": [], "loaded_mb": 0.1}, "phone": {"problems": [], "loaded_mb": 2.0}}' ;;
rsvg-convert) echo "$2 $(cat "$5")" >"$7" ;;
aapt2)
  out=$(WANT=-o after "$@")
  [[ $1 == link ]] && cat "$(WANT=--manifest after "$@")" >>"$CALLS"
  echo "$1" >"$out" ;;
javac) out=$(WANT=-d after "$@"); mkdir -p "$out/sub"; touch "$out/B.class" "$out/sub/A.class" ;;
java) echo dex >"$(WANT=--output after "$@")/classes.dex" ;;
zip) find assets classes.dex -type f -exec sha256sum {} + | sort -k2 >"$3" ;;
zipalign) cp "$3" "$4" ;;
apksigner) touch "${!#}.idsig" ;;
store.sh)
  [[ -e $HOME/store-is-down ]] && { echo 'no store' >&2; exit 3; }
  [[ $1 == next ]] && echo '{"version_code": 7, "version_name": "1.2", "repo": "kuhyx/x", "commit": "abc", "notes": "ż new", "release_name": "x-1.2"}' ;;
esac
exit 0
''';

/// One of the twins with a home, a repo and a site of its own.
class World {
  World(this.root, this.command, this.apps, String url, String utils)
    : environment = {
        'HOME': '${root.text}/home',
        'PATH': '${root.text}/bin:${Platform.environment['PATH']}',
        'LANG': 'C.UTF-8',
        'TMPDIR': '${root.text}/tmp',
        'CALLS': '${root.text}/calls',
        'SITE_APPS_DIR': '${root.text}/live',
        'SITE_APPS_URL': url,
        'SITE_APP_UTILS': utils,
        'UTILS_GATE': 'python',
        'PYTHONDONTWRITEBYTECODE': '1',
        'PYTHONUNBUFFERED': '1',
        'GIT_CONFIG_GLOBAL': '/dev/null',
        for (final who in ['AUTHOR', 'COMMITTER']) ...{
          'GIT_${who}_NAME': 'a',
          'GIT_${who}_EMAIL': 'a@b.c',
          'GIT_${who}_DATE': '2027-01-01T00:00:00Z',
        },
      } {
    const sdk = 'home/sdk/foss-android-sdk';
    for (final path in [
      for (final name in ['uv', 'rsvg-convert', 'javac', 'java', 'zip'])
        'bin/$name',
      for (final name in ['aapt2', 'zipalign', 'apksigner'])
        '$sdk/build-tools/36.0.0/$name',
      'home/src/app-store/scripts/store.sh',
    ]) {
      File('${root.text}/$path').parent.createSync(recursive: true);
      Link('${root.text}/$path').createSync('${root.text}/tool');
    }
    put('tool', _tool.trimLeft());
    Process.runSync('chmod', ['+x', '${root.text}/tool']);
    put('$sdk/platforms/android-36/android.jar', 'jar');
    // The real one comes from the net.
    put('home/.cache/site-apps/android/r8-8.13.19.jar', 'd8');
    put(
      'home/.android/release/key.properties',
      '# a key\nstoreFile=/k\nstorePassword=s=1\nkeyAlias=a\nkeyPassword=p\n',
    );
    Directory('${root.text}/tmp').createSync();
    putPyodide(root / 'live/shared');
  }

  final PythonPath root;
  final List<String> command;

  /// The names its apps may have.
  final List<String> apps;
  final Map<String, String> environment;

  void put(String path, String text) => File('${root.text}/$path')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// [text] without what may differ: the world, and the names of temporary
  /// folders.
  String same(String text) => text
      .replaceAll(root.text, 'WORLD')
      .replaceAll(
        RegExp('(site-app-|site-android-|site-app-place-)[A-Za-z0-9_]+'),
        'TEMP',
      )
      // The end of what bun says: it starts elsewhere when a path is longer.
      .replaceAll(
        RegExp(
          r'^\S+ is not folded in, bun says: [\s\S]*?'
          r'(?=^(?:demo\d: |my-app\d: |building |\S+ is not folded)|(?![\s\S]))',
          multiLine: true,
        ),
        'NOT FOLDED\n',
      )
      .replaceAll('headers.dart', 'headers.py')
      .replaceAll(
        'is not a page that the sandbox is in',
        'is not a page publish.stage made',
      )
      .replaceAll(
        RegExp(r'"published": "\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\+00:00"'),
        'PUBLISHED',
      );

  Future<List<Object?>> publish(List<String> arguments) async {
    put('calls', '');
    final done = await Process.run(
      command.first,
      [...command.skip(1), '--repo', '${root.text}/repo', ...arguments],
      environment: environment,
      includeParentEnvironment: false,
    );
    final errors = '${done.stderr}'.split('\n').where(_ours);
    expect(Directory('${root.text}/tmp').listSync(), isEmpty);
    return [
      done.exitCode,
      same('${done.stdout}'),
      same(errors.join('\n')),
      same(File('${root.text}/calls').readAsStringSync()),
      _site(),
    ];
  }

  // bun names its own temporary file in what it prints.
  static bool _ours(String line) => !line.contains('.fold-entry');

  Map<String, String> _site() => {
    for (final MapEntry(:key, :value) in treeOf(root / 'live').entries)
      if (!key.startsWith('shared/'))
        key: key.endsWith('.gz')
            ? latin1.decode(gzip.decode(latin1.encode(value)))
            : same(utf8.decode(latin1.encode(value), allowMalformed: true)),
    // The fake `zip` makes a list of what is in it.
    for (final name in apps)
      if (File('${root.text}/home/.cache/site-apps/android/$name.apk')
          case final apk when apk.existsSync())
        '$name.apk': apk.readAsStringSync(),
  };
}

/// Into how many suites the rounds go.
const int _parts = 4;

/// The rounds of one [part]: `whole_twin_<part>_test.dart` share them out, and
/// run side by side.
void wholeTwinTests(int part) {
  final seed = int.parse(Platform.environment['SEED'] ?? '1');
  final rounds = int.parse(Platform.environment['ROUNDS'] ?? '8');
  final utils = Directory.current.parent.path;
  // Names of its own: an app is checked on a port made from its name, and two
  // parts would take it from each other.
  final names = ['demo$part', 'my-app$part'];
  late Directory temp;
  late HttpServer server;
  late String program;
  var served = '';
  var answer = policy;

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('site-whole-');
    program = '${temp.path}/site_app';
    final done = await Process.run(Platform.resolvedExecutable, [
      'compile', 'exe', 'bin/site_app.dart', '-o', program, //
    ]);
    expect(done.exitCode, 0, reason: '${done.stdout}${done.stderr}');
    server = await HttpServer.bind('127.0.0.1', 0)
      ..listen((request) async {
        final page = File('$served${request.uri.path}index.html');
        request.response.headers
          ..contentType = ContentType.html
          ..set('Content-Security-Policy', answer);
        request.response.write(page.readAsStringSync());
        await request.response.close();
      });
  });
  tearDownAll(() async {
    await server.close(force: true);
    temp.deleteSync(recursive: true);
  });

  test('random repos are published alike', () async {
    for (var round = part; round < rounds; round += _parts) {
      final fuzz = Fuzz(seed * 1000 + round);
      final home = PythonPath('${temp.path}/r$round');
      final url = 'http://127.0.0.1:${server.port}';
      final worlds = [
        World(home / 'dart', [program, 'publish'], names, url, utils),
        World(
          home / 'python',
          ['python3', '$utils/site_app/publish.py'],
          names,
          url,
          utils,
        ),
      ];
      void both(void Function(World world) change) => worlds.forEach(change);
      void source(String app) {
        final from = home / 'src-$app';
        if (Directory(from.text).existsSync()) {
          Directory(from.text).deleteSync(recursive: true);
        }
        fuzz.build(from, app);
        if (fuzz.chance(80)) {
          final broken = fuzz.chance(20) ? 'BROKEN' : '';
          File('${from.text}/index.html').writeAsStringSync(
            '<html><head><title>${fuzz.random.nextInt(99)}</title></head>'
            '<body><script src="a.js"></script>$broken</body></html>',
          );
        }
        both((world) {
          final to = Directory('${world.root.text}/repo/src/$app');
          if (to.existsSync()) to.deleteSync(recursive: true);
          to.parent.createSync(recursive: true);
          Process.runSync('cp', ['-r', from.text, to.path]);
        });
      }

      final apps = [names.first, if (fuzz.chance(50)) names.last];
      final tables = [
        for (final app in apps)
          () {
            final android = fuzz.chance(60);
            final end = fuzz.chance(8) ? '; exit 4' : '';
            final build =
                'echo building \$SITE_BASE \$SITE_NAME; rm -rf dist/$app; '
                'mkdir -p dist; cp -r src/$app dist/$app$end';
            return [
              if (apps.length == 1) '[site_app]' else '[[site_app]]',
              'name = "$app"',
              'title = "${fuzz.pick(['Żółw', 'a demo', 'A demo'])}"',
              "summary = 'A demo \"ż\".'",
              'kind = "${fuzz.pick(['tool', 'game'])}"',
              if (fuzz.chance(30)) 'limits = "No sync."',
              if (android && fuzz.chance(30)) 'phone_only = true',
              "build = '$build'",
              'dist = "dist/$app"',
              if (android) ...['[site_app.android]', 'label = "Demo"'],
            ].join('\n');
          }(),
      ];
      final icon = fuzz.chance(90);
      both((world) {
        world
          ..put('repo/repo-contract.toml', '${tables.join('\n\n')}\n')
          ..put('repo/.gitignore', 'dist\n');
        if (icon) {
          for (final name in ['', '_foreground', '_monochrome']) {
            world.put('repo/assets/icon/icon$name.svg', '<svg>$name</svg>');
          }
        }
      });
      apps.forEach(source);
      both((world) {
        for (final arguments in [
          ['init', '-q'],
          ['add', '-A'],
          ['commit', '-qm', 'a'],
        ]) {
          final done = Process.runSync(
            'git',
            ['-C', '${world.root.text}/repo', ...arguments],
            environment: world.environment,
            includeParentEnvironment: false,
          );
          expect(done.exitCode, 0, reason: '${done.stderr}');
        }
      });

      for (var step = 0; step < 5; step++) {
        if (fuzz.chance(30)) source(fuzz.pick(apps));
        final down = fuzz.chance(20);
        answer = fuzz.chance(15) ? "default-src 'self'" : policy;
        both((world) {
          final mark = File('${world.root.text}/home/store-is-down');
          if (down) {
            mark.createSync();
          } else if (mark.existsSync()) {
            mark.deleteSync();
          }
        });
        final arguments = [
          if (fuzz.chance(35)) '--check',
          if (fuzz.chance(20)) '--fresh',
          if (fuzz.chance(15)) '--no-build',
          if (fuzz.chance(15)) '--debug-apk',
          if (fuzz.chance(20)) ...['--only', fuzz.pick(names)],
          if (fuzz.chance(15)) ...['--shots', 'SHOTS'],
        ];
        final said = <List<Object?>>[];
        for (final world in worlds) {
          served = '${world.root.text}/live';
          said.add(
            await world.publish([
              for (final word in arguments)
                if (word == 'SHOTS') '${world.root.text}/shots' else word,
            ]),
          );
        }
        final why = 'seed $seed, round $round, step $step: $arguments';
        if (Platform.environment['SHOW'] != null) {
          stderr.writeln('$why\n${said[1].take(4).join('\n')}');
        }
        for (var at = 0; at < 5; at++) {
          expect(said[0][at], said[1][at], reason: why);
        }
      }
      Directory(home.text).deleteSync(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 20)));
}
