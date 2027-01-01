import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chromium/chromium.dart';
import 'package:python_compat/python_compat.dart';

const String _chromium = '/usr/local/bin/chromium';
const String _phoneAgent =
    'Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/155.0.0.0 Mobile Safari/537.36';
const List<String> _flags = [
  '--use-angle=swiftshader',
  '--enable-unsafe-swiftshader',
];

/// The icons of the site itself, which the test server has not.
const List<String> _icons = ['/favicon.ico', '/logo/favicon.svg'];
const int _minColours = 8;
const int _paintTries = 30;
const Duration _loadPatience = Duration(seconds: 90);

typedef _View = ({String name, int width, int height, bool phone});

const List<_View> _views = [
  (name: 'desktop', width: 1280, height: 800, phone: false),
  (name: 'phone', width: 390, height: 844, phone: true),
];

// sandbox.js replaces `window.localStorage`, and the real one cannot be found
// again after that. So a handle is kept before any script of the page runs.
const String _keepStorage = 'window.__rawStorage = window.localStorage;';
const String _stored =
    'Array.from({length: window.__rawStorage.length}, '
    '(_, i) => window.__rawStorage.key(i))';

final Set<Chromium> _running = {};

/// Ends the browsers of [smokeTest], for a program that is told to stop.
Future<void> stopBrowsers() =>
    Future.wait([for (final browser in _running) browser.stop()]);

/// Loads the app [name] at [url] on a desktop and on a phone, and names what is
/// broken under `problems` of each.
///
/// The page must answer, paint something, throw nothing, ask no other host for
/// anything, be no wider than the screen, and store only under names that
/// start with `app:<name>:`. Screenshots go into [shots].
Future<Map<String, Object?>> smokeTest(
  String url,
  String name, {
  PythonPath? shots,
}) async {
  final found = await Future.wait([
    for (final view in _views) _Visit(view, url, name, shots).run(),
  ]);
  return {for (final (at, view) in _views.indexed) view.name: found[at]};
}

/// Whether a verdict of [smokeTest] names no problem.
bool passed(Map<String, Object?> verdict) => verdict.values.every(
  (view) => view is Map && (view['problems'] as List?)?.isEmpty == true,
);

String _short(Object? text, int most) {
  final all = '$text';
  return all.length > most ? all.substring(0, most) : all;
}

class _Visit {
  _Visit(this._view, this._url, this._name, this._shots);

  final _View _view;
  final String _url;
  final String _name;
  final PythonPath? _shots;

  final Set<String> _bad = {};
  int _bytes = 0;
  late final String _origin = _url.split('/').take(3).join('/');
  late final CdpSession _page;

  /// A page of its own that shrinks the screenshots.
  late final CdpSession _easel;

  /// One view in a browser of its own.
  Future<Map<String, Object?>> run() async {
    Chromium? browser;
    try {
      browser = await Chromium.start(executable: _chromium, flags: _flags);
      _running.add(browser);
      _easel = await browser.newPage(background: true);
      _page = await browser.newPage();
      return await _visit();
    } on Exception catch (error) {
      return {
        'problems': ['did not load: ${_short(error, 300)}'],
      };
    } finally {
      if (browser != null && _running.remove(browser)) await browser.stop();
    }
  }

  Future<Map<String, Object?>> _visit() async {
    _page.events.listen(_note);
    await _prepare();
    await _open();
    final (shot, colours) = await _painted();
    if (colours < _minColours) _bad.add('blank page: $colours colour(s)');
    final wide = await _page.evaluate(
      'document.documentElement.scrollWidth - window.innerWidth',
    );
    if (wide is num && wide > 1) {
      _bad.add('page is ${pythonStrOf(wide)}px wider than the screen');
    }
    const viewport = "!!document.querySelector('meta[name=viewport]')";
    if (await _page.evaluate(viewport) != true) {
      _bad.add('no viewport meta tag');
    }
    final keys = (await _page.evaluate(_stored))! as List<Object?>;
    final prefix = 'app:$_name:';
    final stray = [
      for (final key in keys.cast<String>())
        if (!key.startsWith(prefix)) pythonReprOf(key),
    ];
    if (stray.isNotEmpty) {
      _bad.add('storage outside $prefix: [${stray.take(5).join(', ')}]');
    }
    await _keep(shot);
    return {
      'problems': _bad.toList()..sort(compareByCodePoint),
      'loaded_mb': double.parse((_bytes / 1e6).toStringAsFixed(1)),
      'colours': colours,
    };
  }

  /// The page as Playwright would make it: size, touch, name and focus.
  Future<void> _prepare() async {
    final phone = _view.phone;
    final commands = <(String, Map<String, Object?>)>[
      ('Page.enable', {}),
      ('Runtime.enable', {}),
      ('Log.enable', {}),
      ('Network.enable', {}),
      ('Target.setAutoAttach', _attach),
      (
        'Emulation.setDeviceMetricsOverride',
        {
          'width': _view.width,
          'height': _view.height,
          'deviceScaleFactor': phone ? 2 : 1,
          'mobile': phone,
        },
      ),
      if (phone) ('Emulation.setTouchEmulationEnabled', {'enabled': true}),
      if (phone) ('Emulation.setUserAgentOverride', {'userAgent': _phoneAgent}),
      ('Emulation.setFocusEmulationEnabled', {'enabled': true}),
      (
        'Emulation.setEmulatedMedia',
        {
          'features': [
            {'name': 'prefers-color-scheme', 'value': 'light'},
          ],
        },
      ),
      ('Page.addScriptToEvaluateOnNewDocument', {'source': _keepStorage}),
    ];
    for (final (method, params) in commands) {
      await _page.call(method, params);
    }
  }

  static const Map<String, Object?> _attach = {
    'autoAttach': true,
    'waitForDebuggerOnStart': true,
    'flatten': true,
  };

  Future<void> _open() async {
    final tree = await _page.call('Page.getFrameTree');
    final blank = ((tree['frameTree']! as Map)['frame'] as Map)['loaderId'];
    final loaded = Completer<void>();
    final listening = _page.events.listen((event) {
      final params = event.params;
      if (event.method == 'Page.lifecycleEvent' &&
          params['name'] == 'load' &&
          params['loaderId'] != blank &&
          !loaded.isCompleted) {
        loaded.complete();
      }
    });
    try {
      await _page.call('Page.setLifecycleEventsEnabled', {'enabled': true});
      final went = await _page.call('Page.navigate', {
        'url': _url,
      }, _loadPatience);
      if (went['errorText'] case final Object why) throw CdpError('$why');
      await loaded.future.timeout(
        _loadPatience,
        onTimeout: () =>
            throw CdpError('$_url did not load in ${_loadPatience.inSeconds}s'),
      );
    } finally {
      await listening.cancel();
    }
  }

  void _note(CdpEvent event) {
    final params = event.params;
    switch (event.method) {
      case 'Network.requestWillBeSent':
        if (params['redirectResponse'] case final Map<String, Object?> reply) {
          _noteReply(reply);
        }
        final url = '${(params['request']! as Map)['url']}';
        if (![_origin, 'data:', 'blob:', 'about:'].any(url.startsWith)) {
          _bad.add('asked another host: ${_short(url, 160)}');
        }
      case 'Network.responseReceived':
        _noteReply(params['response']! as Map<String, Object?>);
      case 'Runtime.consoleAPICalled' when params['type'] == 'error':
        final parts = (params['args']! as List).cast<Map<String, Object?>>();
        final text = parts
            .map((part) => part['value'] ?? part['description'] ?? '')
            .join(' ');
        final frames = (params['stackTrace'] as Map?)?['callFrames'] as List?;
        final from = frames == null || frames.isEmpty
            ? ''
            : '${(frames.first as Map)['url']}';
        _noteError(text, from);
      case 'Log.entryAdded':
        final entry = params['entry']! as Map;
        if (entry['level'] == 'error') {
          _noteError('${entry['text']}', '${entry['url'] ?? ''}');
        }
      case 'Runtime.exceptionThrown':
        final thrown = params['exceptionDetails']! as Map;
        final exception = thrown['exception'] as Map?;
        final text =
            exception?['description'] ?? exception?['value'] ?? thrown['text'];
        _bad.add('uncaught: ${_short('$text'.split('\n').first, 300)}');
      case 'Page.javascriptDialogOpening':
        final leaving = params['type'] == 'beforeunload';
        unawaited(
          _page
              .call('Page.handleJavaScriptDialog', {'accept': leaving})
              .catchError((Object _) => const <String, Object?>{}),
        );
      case 'Target.attachedToTarget':
        unawaited(_watchWorker('${params['sessionId']}'));
    }
  }

  void _noteReply(Map<String, Object?> reply) {
    final url = '${reply['url']}';
    for (final MapEntry(:key, :value)
        in (reply['headers'] as Map? ?? const {}).entries) {
      if ('$key'.toLowerCase() == 'content-length') {
        _bytes += int.tryParse('$value') ?? 0;
      }
    }
    final status = reply['status'];
    if (status is num && status >= 400 && !_icons.any(url.endsWith)) {
      _bad.add('HTTP ${status.toInt()}: ${_short(url, 160)}');
    }
  }

  void _noteError(String text, String from) {
    if (_icons.any(from.contains)) return;
    _bad.add('console error: ${_short(text, 300)}');
  }

  /// Listens to a worker too, then lets it start.
  Future<void> _watchWorker(String session) async {
    for (final (method, params) in <(String, Map<String, Object?>)>[
      ('Runtime.enable', {}),
      ('Network.enable', {}),
      ('Target.setAutoAttach', _attach),
      ('Runtime.runIfWaitingForDebugger', {}),
    ]) {
      try {
        await _page.callIn(session, method, params);
      } on CdpError {
        // Not each kind of worker knows each command.
      }
    }
  }

  Future<String> _shoot() async {
    final shot = await _page.call('Page.captureScreenshot', {'format': 'png'});
    return shot['data']! as String;
  }

  /// The screenshot once the page has painted something, or the last blank
  /// one, and how many colours it has.
  Future<(String, int)> _painted() async {
    var (shot, seen) = ('', 0);
    for (var tries = _paintTries; tries > 0; tries--) {
      await Future<void>.delayed(const Duration(seconds: 1));
      shot = await _shoot();
      seen = await _colours(shot);
      if (seen >= _minColours) {
        await Future<void>.delayed(const Duration(seconds: 2));
        shot = await _shoot();
        return (shot, await _colours(shot));
      }
    }
    return (shot, seen);
  }

  /// Draws a PNG [width] by [height] on a canvas `c` and returns what [then]
  /// makes of it.
  Future<Object?> _draw(String png, int width, int height, String then) =>
      _easel.evaluate('''
(async () => {
  const raw = Uint8Array.from(atob('$png'), (one) => one.charCodeAt(0));
  const image = await createImageBitmap(new Blob([raw], {type: 'image/png'}));
  const canvas = new OffscreenCanvas($width, $height);
  const c = canvas.getContext('2d');
  c.imageSmoothingQuality = 'high';
  c.drawImage(image, 0, 0, $width, $height);
  $then
})()''');

  /// How many colours the shrunk screenshot has; 1 means blank.
  Future<int> _colours(String png) async {
    final count = await _draw(png, 160, 160, '''
const data = c.getImageData(0, 0, 160, 160).data;
const seen = new Set();
for (let i = 0; i < data.length; i += 4)
  seen.add(data[i] << 16 | data[i + 1] << 8 | data[i + 2]);
return seen.size;''');
    return (count! as num).toInt();
  }

  /// Writes the screenshot, and that of the phone also as the small picture of
  /// the app list.
  Future<void> _keep(String png) async {
    final shots = _shots;
    if (shots == null) return;
    Directory(shots.text).createSync(recursive: true);
    File(
      (shots / '$_name-${_view.name}.png').text,
    ).writeAsBytesSync(base64Decode(png));
    if (!_view.phone) return;
    final card = await _draw(png, _view.width, _view.height, '''
const blob = await canvas.convertToBlob({type: 'image/webp', quality: 0.78});
const bytes = new Uint8Array(await blob.arrayBuffer());
let text = '';
for (const one of bytes) text += String.fromCharCode(one);
return btoa(text);''');
    File(
      (shots / '$_name-card.webp').text,
    ).writeAsBytesSync(base64Decode(card! as String));
  }
}
