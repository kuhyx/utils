import 'dart:convert';
import 'dart:io';

import 'package:python_compat/lock.dart';
import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/site_app.dart';
import 'package:site_app/src/android.dart';
import 'package:site_app/src/build.dart';
import 'package:site_app/src/files.dart';
import 'package:site_app/src/fold.dart';
import 'package:site_app/src/fonts.dart';
import 'package:site_app/src/headers.dart';
import 'package:site_app/src/place.dart';
import 'package:site_app/src/reuse.dart';
import 'package:site_app/src/serve.dart';
import 'package:site_app/src/squeeze.dart';
import 'package:site_app/src/stage.dart';
import 'package:site_app/src/tools.dart';

const String _shot = '_shot.webp';

/// What a browser verdict depends on, besides the build: the code that stages
/// and checks it, in the checkout of utils.
const List<String> _checkers = [
  'site_app/sandbox.js',
  'site_app_dart/lib/src/fold.dart',
  'site_app_dart/lib/src/fonts.dart',
  'site_app_dart/lib/src/headers.dart',
  'site_app_dart/lib/src/serve.dart',
  'site_app_dart/lib/src/smoke.dart',
  'site_app_dart/lib/src/stage.dart',
  'chromium_dart/lib/src/browser.dart',
  'chromium_dart/lib/src/session.dart',
];

/// How to publish: the options of the command line.
typedef Wishes = ({
  bool build,
  bool fresh,
  bool check,
  bool debugApk,
  PythonPath shots,
});

/// Takes the apps of one repo from source to live.
class Publisher {
  /// Publishes the apps of [repo] and says how it goes.
  Publisher(this._place, this.repo, this._wishes, this._say);

  final Place _place;

  /// The repo.
  final PythonPath repo;
  final Wishes _wishes;
  final Future<void> Function(String line) _say;

  /// Publishes [app], which [builder] builds.
  Future<void> run(SiteApp app, Builder builder) async {
    final name = app.name;
    if (_wishes.build && !await builder.build(app, fresh: _wishes.fresh)) {
      await _say(
        '$name: nothing changed since the last build, using it (--fresh '
        'builds anyway)',
      );
    }
    final live = !_wishes.check && !app.phoneOnly;
    final (megabytes, unshelved) = await withScratch(
      'site-app-',
      (into) => _stageAndCheck(app, into, live: live),
    );
    if (live) await _verifyLive(app);
    final word = live ? 'live at ${_place.url}/$name/' : 'passed';
    await _say('$name: $word (phone loads ${pythonStrOf(megabytes)} MB)');
    if (unshelved != null) throw unshelved;
  }

  /// Gives what the phone loads, and why the store did not take the app: the
  /// site must not wait for the store.
  Future<(Object?, Refused?)> _stageAndCheck(
    SiteApp app,
    PythonPath into, {
    required bool live,
  }) async {
    final name = app.name;
    final dist = distOf(repo, app);
    final root = await stage(_place, dist, app, into);
    await _share(root, into);
    final first = (await foldPages(root, name))['index.html']!;
    final over = first <= budget
        ? ''
        : ', over the $budget that fit one round trip';
    await _say('$name: the first answer is $first bytes$over');
    final card = _wishes.shots / '$name-card.webp';
    final verdict = await _verdict(app, into, card);
    final unshelved = await _android(app, root);
    final megabytes = (verdict['phone']! as Map)['loaded_mb'];
    if (live) {
      File(card.text).copySync((root / _shot).text);
      await squeeze(root);
      await _swap(root, app, megabytes);
    }
    return (megabytes, unshelved);
  }

  /// Fills `/apps/shared/` with the fonts that [root] may ask for, and stages
  /// it next to the app.
  Future<void> _share(PythonPath root, PythonPath into) async {
    await withLock(_place.lock('shared'), () async {
      Directory(_place.shared.text).createSync(recursive: true);
      await mirrorFonts(root, _place.shared / 'fonts');
    });
    Link((into / 'shared').text).createSync(_place.shared.text);
  }

  Future<Map<String, Object?>> _verdict(
    SiteApp app,
    PythonPath into,
    PythonPath card,
  ) async {
    final stamps = Stamps(_place, repo, app);
    final proof = await proofOf(distOf(repo, app), [
      for (final name in _checkers) _place.utils / name,
    ]);
    final known = _wishes.fresh ? null : stamps.verdict(proof, card);
    if (known != null) {
      await _say('${app.name}: this build passed the browser check already');
      return known;
    }
    final verdict = await _smoke(app, into);
    stamps.recordPass(proof, card, verdict);
    return verdict;
  }

  /// Loads the staged app in headless Chromium.
  ///
  /// This goes by the script, not by a call: the build queue of the PC knows
  /// that command as a small one, and looks after the memory of its browsers.
  Future<Map<String, Object?>> _smoke(SiteApp app, PythonPath into) async {
    final server = await serveOnOwnPort(into, app.name);
    final Said said;
    try {
      said = await ask('uv', [
        'run', '-q', '--script', (_place.parts / 'smoke.py').text, //
        'http://127.0.0.1:${server.port}/apps/${app.name}/',
        '--name', app.name, '--shots', _wishes.shots.text,
      ], environment: _place.environment);
    } finally {
      await server.close(force: true);
    }
    final text = textOf(said);
    if (said.code != 0) {
      throw Refused('smoke test failed:\n$text${tail(said.errors, 2000)}');
    }
    return pythonJsonDecode(text)! as Map<String, Object?>;
  }

  Future<Refused?> _android(SiteApp app, PythonPath root) async {
    final look = app.android;
    if (look == null) return null;
    final android = AndroidPack(_place, repo, app, look);
    if (_wishes.check) {
      final apk = await android.pack(
        root,
        code: 1,
        version: 'check',
        debug: _wishes.debugApk,
      );
      await _say('${app.name}: ${apk.text}');
      return null;
    }
    try {
      await _say('${app.name}: ${await android.shelve(root)}');
      return null;
    } on Refused catch (error) {
      return error;
    }
  }

  /// The short commit the build came from, with `+` when the tree was dirty.
  Future<String> _commit() async {
    Future<String> git(List<String> arguments) async =>
        pythonStrip(textOf(await ask('git', ['-C', repo.text, ...arguments])));
    final head = await git(['rev-parse', '--short', 'HEAD']);
    final dirty = await git(['status', '--porcelain']);
    return '$head${dirty.isEmpty ? '' : '+'}';
  }

  /// Moves the staged app [root] into place and updates `catalog.json`.
  Future<void> _swap(PythonPath root, SiteApp app, Object? megabytes) =>
      withLock(_place.lock('catalog'), () async {
        final live = _place.live;
        final target = live / app.name;
        final old = live / '.old-${app.name}';
        final incoming = live / '.new-${app.name}';
        dropTree(old);
        dropTree(incoming);
        await copyTree(root, incoming, follow: true);
        final folder = Directory(target.text);
        if (folder.existsSync()) folder.renameSync(old.text);
        Directory(incoming.text).renameSync(target.text);
        dropTree(old);
        final path = live / 'catalog.json';
        final known = isFile(path)
            ? pythonJsonDecode(needText(path))! as List<Object?>
            : const <Object?>[];
        final entry = <String, Object?>{
          'name': app.name,
          'title': app.title,
          'summary': app.summary,
          'kind': app.kind,
          'limits': app.limits,
          'shot': '/apps/${app.name}/$_shot',
          'loadMb': megabytes,
          'commit': await _commit(),
          'published':
              '${DateTime.now().toUtc().toIso8601String().substring(0, 19)}'
              '+00:00',
        };
        final text = pythonJsonEncode(
          catalogWith(known.cast<Map<String, Object?>>(), entry),
          ascii: false,
          indent: 1,
        );
        replaceFile(path, utf8.encode('$text\n'));
      });

  /// The public address must answer with this app and the strict policy.
  Future<void> _verifyLive(SiteApp app) async {
    final url = '${_place.url}/${app.name}/';
    final reply = await answerOf(url, patience: const Duration(seconds: 20));
    final body = utf8.decode(reply.body, allowMalformed: true);
    if (!body.contains('/apps/${app.name}/$shimName')) {
      throw Refused('$url does not serve this build');
    }
    final found = reply.headers['content-security-policy']?.first;
    if (found != policy) {
      final shown = found == null ? 'None' : pythonReprOf(found);
      throw Refused(
        'live Content-Security-Policy is $shown, not the one in headers.dart',
      );
    }
  }
}

/// The list [known] with [entry] in place of the one of the same name, by
/// title; of two equal titles the one that was first stays first.
List<Map<String, Object?>> catalogWith(
  List<Map<String, Object?>> known,
  Map<String, Object?> entry,
) {
  final all = [
    for (final app in known)
      if (app['name'] != entry['name']) app,
    entry,
  ];
  final keys = [for (final app in all) '${app['title']}'.toLowerCase()];
  final order = [for (var at = 0; at < all.length; at++) at]
    ..sort((a, b) {
      final by = compareByCodePoint(keys[a], keys[b]);
      return by != 0 ? by : a - b;
    });
  return [for (final at in order) all[at]];
}
