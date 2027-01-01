import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/site_app.dart';
import 'package:site_app/src/files.dart';
import 'package:site_app/src/fold.dart';
import 'package:site_app/src/headers.dart';
import 'package:site_app/src/place.dart';
import 'package:site_app/src/reuse.dart';
import 'package:site_app/src/tools.dart';

// The SDK packages of a free build have no d8, so it comes from Google's
// Maven, pinned.
const String _d8 =
    'https://dl.google.com/dl/android/maven2/com/android/tools/r8/8.13.19/'
    'r8-8.13.19.jar';
const String _d8Digest =
    '7712edbae6a71f35937ffc1bd5f4c202919ef2a5e58d3c3544015a868a3cf457';
const List<String> _dexFlags = ['--release', '--min-api', '30'];
const List<String> _javaFlags = [
  '-nowarn', '-encoding', 'UTF-8', '--release', '17', '-Xlint:-options', //
  '-XDstringConcat=inline',
];
const String _bridge = '_android.js';
const String _pyodide = '/apps/shared/pyodide/';

/// The files of Pyodide itself, as `fnmatch` patterns.
const List<String> _core = [
  'pyodide.js', 'pyodide.mjs', 'pyodide.asm.*', 'python_stdlib.zip', //
  'pyodide-lock.json',
];
const Set<String> _scripts = {'.html', '.js', '.mjs'};

/// Each icon: the SVG in the folder of the repo, the resource it becomes, and
/// its pixels.
const List<(String, String, int)> _icons = [
  ('icon.svg', 'mipmap-xxxhdpi/ic_launcher.png', 192),
  ('icon_foreground.svg', 'drawable-xxxhdpi/ic_front_art.png', 432),
  ('icon_monochrome.svg', 'drawable-xxxhdpi/ic_mono_art.png', 432),
];
final RegExp _firstScript = pythonRegExp(
  r'<script\b.*?</script>',
  dotAll: true,
);
final RegExp _loads = RegExp(r'loadPackage\(([^)]*)\)');
final RegExp _quoted = pythonRegExp(r'''["']([\w.-]+)["']''');

/// Packs the browser app [app] of [repo] as an Android app for the app store.
///
/// The build that publishing staged, sandboxed and scanned, goes into an APK
/// with one shared WebView activity around it. It works offline and has no
/// INTERNET permission. No Gradle: aapt2, javac and d8 take some 5 seconds,
/// and the activity is compiled once for all apps.
class AndroidPack {
  /// Packs [app], whose `[site_app.android]` table is [look].
  AndroidPack(this._place, this.repo, this.app, this.look);

  final Place _place;

  /// The repo of the app.
  final PythonPath repo;

  /// The app.
  final SiteApp app;

  /// Its name on the phone and the folder of its icons.
  final AndroidApp look;

  late final PythonPath _template = _place.parts / 'android';
  late final PythonPath _out = _place.cache / 'android';
  late final PythonPath _sdk = PythonPath(
    _place.environment['ANDROID_HOME'] ??
        '${_place.home.text}/sdk/foss-android-sdk',
  );
  late final PythonPath _tools = _sdk / 'build-tools/36.0.0';
  late final PythonPath _platform = _sdk / 'platforms/android-36/android.jar';
  late final PythonPath _store = _place.home / 'src/app-store/scripts/store.sh';

  /// The application id: fixed for good, since the phone knows the app by it.
  String get package => 'com.kuhy.${app.name.replaceAll('-', '_')}';

  Future<String> _run(
    String program,
    List<String> arguments, {
    PythonPath? folder,
    Map<String, String>? environment,
  }) async {
    final said = await ask(
      program,
      arguments,
      folder: folder?.text,
      environment: environment,
    );
    final text = textOf(said);
    if (said.code == 0) return text;
    final why = tail(said.errors.isEmpty ? text : said.errors, 2000);
    throw Refused('${PythonPath(program).name} failed:\n$why');
  }

  /// The Pyodide files that the build below [root] loads: the runtime, and
  /// each package it names with what that needs.
  List<PythonPath> pythonFiles(PythonPath root) {
    final using = [
      for (final path in below(root))
        if (_scripts.contains(path.suffix) && isFile(path))
          if (needText(path) case final text when text.contains(_pyodide)) text,
    ];
    if (using.isEmpty) return [];
    final home = _place.shared / 'pyodide';
    final there = [
      for (final path in below(home))
        if (path.parent == home && path.suffix != '.br' && path.suffix != '.gz')
          path,
    ];
    final files = [
      for (final glob in _core) ...there.where((p) => fnmatch(p.name, glob)),
    ];
    final lock = pythonJsonDecode(needText(home / 'pyodide-lock.json'));
    final known = (lock! as Map<String, Object?>)['packages']! as Map;
    final todo = [
      for (final text in using)
        for (final call in _loads.allMatches(text))
          for (final name in _quoted.allMatches(call[1]!)) name[1]!,
    ];
    final done = <String>{};
    while (todo.isNotEmpty) {
      final name = todo.removeLast().toLowerCase();
      if (!done.add(name)) continue;
      final entry = known[name];
      if (entry is! Map) {
        throw Refused(
          'loadPackage names ${pythonReprOf(name)}, which Pyodide does not '
          'have',
        );
      }
      files.add(home / (entry['file_name'] as String));
      todo.addAll((entry['depends'] as List).cast<String>());
    }
    return files;
  }

  /// Fills [assets]: the staged build [root] with the bridge in each page, the
  /// shared files it uses, the policy.
  Future<void> layOut(PythonPath root, PythonPath assets) async {
    final site = assets / 'site' / app.name;
    await copyTree(root, site, follow: true);
    File((_template / 'bridge.js').text).copySync((site / _bridge).text);
    for (final page in pagesBelow(site)) {
      final text = needText(page);
      final first = _firstScript.firstMatch(text);
      if (first == null || !first[0]!.contains('/apps/${app.name}/$shimName')) {
        throw Refused(
          '${page.relativeTo(site)!.text} is not a page that the sandbox is in',
        );
      }
      final tag = '<script src="/apps/${app.name}/$_bridge"></script>';
      writeText(page, text.replaceRange(first.end, first.end, tag));
    }
    final python = assets / 'site/shared/pyodide';
    for (final path in pythonFiles(root)) {
      Directory(python.text).createSync(recursive: true);
      File(path.text).copySync((python / path.name).text);
    }
    writeText(assets / 'policy.txt', policy);
  }

  /// The d8 jar, downloaded once.
  Future<PythonPath> _dexer() async {
    final jar = _out / _d8.split('/').last;
    if (!isFile(jar)) {
      final bytes = await download(_d8);
      if ('${sha256.convert(bytes)}' != _d8Digest) {
        throw const Refused('$_d8 is not the pinned file');
      }
      replaceFile(jar, bytes);
    }
    return jar;
  }

  List<PythonPath> get _sources => [
    for (final path in below(_template / 'java'))
      if (path.suffix == '.java') path,
  ];

  /// What the compiled activity is made of: its sources, the pinned d8, the
  /// flags and the SDK it is built against.
  String get codeKey => digestOf(
    [
      _d8Digest, ..._javaFlags, ..._dexFlags, //
      for (final path in [_platform, ..._sources]) ...[
        path.name,
        digestOfFile(path),
      ],
    ].join('\x00'),
  ).substring(0, 16);

  /// The activity as `classes.dex`, compiled once: no app changes it, and each
  /// compile waits for a build slot.
  Future<PythonPath> _compile(PythonPath work) async {
    final kept = _out / 'classes-$codeKey.dex';
    if (isFile(kept)) return kept;
    final (classes, dex) = (work / 'classes', work / 'dex');
    Directory(dex.text).createSync();
    await _run('javac', [
      ..._javaFlags, '-cp', _platform.text, '-d', classes.text, //
      for (final path in _sources) path.text,
    ]);
    await _run('java', [
      '-cp', (await _dexer()).text, 'com.android.tools.r8.D8', //
      ..._dexFlags, '--lib', _platform.text, '--output', dex.text,
      for (final path in below(classes))
        if (path.suffix == '.class') path.text,
    ]);
    final made = File((dex / 'classes.dex').text);
    replaceFile(kept, made.readAsBytesSync());
    return kept;
  }

  /// The resources of the template plus the icons of the app, compiled.
  Future<PythonPath> resources(PythonPath work) async {
    final res = work / 'res';
    await copyTree(_template / 'res', res, follow: true);
    for (final (source, target, size) in _icons) {
      final art = repo / look.icon / source;
      if (!isFile(art)) {
        throw Refused(
          '${look.icon}/$source is missing: testsAndMisc python_pkg/app_icons '
          'draws it',
        );
      }
      Directory((res / target).parent.text).createSync(recursive: true);
      await _run('rsvg-convert', [
        '-w', '$size', '-h', '$size', art.text, '-o', (res / target).text, //
      ]);
    }
    final made = work / 'res.zip';
    await _run((_tools / 'aapt2').text, [
      'compile', '--dir', res.text, '-o', made.text, //
    ]);
    return made;
  }

  /// Aligns [apk] into [out] and signs it with the release key; the passwords
  /// go by environment, not by command line.
  Future<void> _sign(PythonPath apk, PythonPath out) async {
    final file = _place.home / '.android/release/key.properties';
    final key = {
      for (final line in pythonSplitLines(needText(file)))
        if (line.contains('=') && !line.startsWith('#'))
          line.substring(0, line.indexOf('=')): line.substring(
            line.indexOf('=') + 1,
          ),
    };
    String need(String name) =>
        key[name] ?? (throw Refused('${file.text} has no $name'));
    await _run((_tools / 'zipalign').text, ['-f', '4', apk.text, out.text]);
    await _run(
      (_tools / 'apksigner').text,
      [
        'sign', '--ks', need('storeFile'), //
        '--ks-key-alias', need('keyAlias'),
        '--ks-pass', 'env:SITE_KS', '--key-pass', 'env:SITE_KEY', out.text,
      ],
      environment: {
        ..._place.environment,
        'SITE_KS': need('storePassword'),
        'SITE_KEY': need('keyPassword'),
      },
    );
    final rest = File('${out.text}.idsig');
    if (rest.existsSync()) rest.deleteSync();
  }

  /// Builds the signed APK of the staged build [root]. With [debug] it opens
  /// in `chrome://inspect`.
  Future<PythonPath> pack(
    PythonPath root, {
    required int code,
    required String version,
    bool debug = false,
  }) async {
    Directory(_out.text).createSync(recursive: true);
    final apk = _out / '${app.name}.apk';
    await withScratch('site-android-', (work) async {
      await layOut(root, work / 'assets');
      final manifest = work / 'AndroidManifest.xml';
      writeText(
        manifest,
        needText(_template / 'AndroidManifest.xml')
            .replaceAll('@PACKAGE@', package)
            .replaceAll('@LABEL@', look.label)
            .replaceAll('@NAME@', app.name),
      );
      final made = await resources(work);
      await _run((_tools / 'aapt2').text, [
        'link', '-o', (work / 'app.apk').text, '-I', _platform.text, //
        '--manifest', manifest.text, '--version-code', '$code',
        '--version-name', version, if (debug) '--debug-mode', made.text,
      ]);
      File((await _compile(work)).text).copySync((work / 'classes.dex').text);
      // Zipped by hand: aapt2 leaves out folders that start with "_", as
      // Astro's do.
      await _run('zip', [
        '-qr', '-X', 'app.apk', 'classes.dex', 'assets', //
      ], folder: work);
      await _sign(work / 'app.apk', apk);
    });
    return apk;
  }

  /// What the APK of [root] is made of, so that an unchanged app does not
  /// become a new release.
  String digest(PythonPath root) {
    final (label, icon) = (pythonReprOf(look.label), pythonReprOf(look.icon));
    final all = <Digest>[];
    final sink =
        sha256.startChunkedConversion(
          ChunkedConversionSink<Digest>.withCallback(all.addAll),
        )..add(
          utf8.encode(
            '(${pythonReprOf(app.name)}, Android(label=$label, icon=$icon), '
            '${pythonReprOf(policy)})',
          ),
        );
    for (final path in [
      ...below(root),
      ...below(_template),
      for (final (name, _, _) in _icons) repo / look.icon / name,
    ]) {
      if (!isFile(path)) continue;
      sink
        ..add([...utf8.encode(path.name), 0])
        ..add(File(path.text).readAsBytesSync());
    }
    sink.close();
    return '${all.single}';
  }

  /// Packs the next release and adds it to the store; says what happened.
  Future<String> shelve(PythonPath root) async {
    final stamp = _out / '${app.name}.shelved';
    final now = digest(root);
    if (pythonReadText(stamp.text) == now) {
      return 'the phone app is on the shelf already, nothing changed';
    }
    final said = await _run(_store.text, [
      'next',
      package,
      '--repo',
      repo.text,
    ]);
    final plan = pythonJsonDecode(said)! as Map<String, Object?>;
    String of(String name) => plan[name]! as String;
    final version = of('version_name');
    final apk = await pack(
      root,
      code: plan['version_code']! as int,
      version: version,
    );
    // The scan passed and the build has no private input, so the app of a
    // public repo may be public too.
    await _run(_store.text, [
      'add', apk.text, '--repo', of('repo'), '--commit', of('commit'), //
      '--notes', of('notes'), '--nothing-private',
    ]);
    writeText(stamp, now);
    return 'the phone app ${look.label} $version (${of('release_name')}) is on '
        'the shelf';
  }
}
