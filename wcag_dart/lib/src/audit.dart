import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chromium/chromium.dart';

/// One thing that fails: the rule, where it is and what is wrong.
typedef Finding = ({String rule, String where, String what});

/// How a page is looked at, and which checks run there.
typedef View = ({String name, int width, String scheme, List<String> checks});

const List<String> _looks = ['axe', 'edge', 'focus'];

/// Both themes, and the two widths: 320 px is 1280 px at 400 % (1.4.10).
const List<View> views = [
  (
    name: 'wide dark',
    width: 1280,
    scheme: 'dark',
    checks: [..._looks, 'target', 'spacing', 'prose', 'reflow'],
  ),
  (name: 'wide light', width: 1280, scheme: 'light', checks: _looks),
  (
    name: 'narrow',
    width: 320,
    scheme: 'light',
    checks: ['axe', 'target', 'spacing', 'reflow'],
  ),
];

const Duration _patience = Duration(seconds: 30);

/// The checks of one view. A page of 3000 rows needs more than [_patience],
/// and a stopped check would hide all that it had found.
const Duration _patienceOfChecks = Duration(minutes: 5);

/// Fonts, scripts and the first requests are done, or a second has passed.
const String _settled = '''
new Promise((done) => {
  const end = () => requestAnimationFrame(() => requestAnimationFrame(done));
  const wait = Promise.all([document.fonts.ready, new Promise((r) => setTimeout(r, 250))]);
  Promise.race([wait, new Promise((r) => setTimeout(r, 1000))]).then(end);
})''';

Future<void> _open(CdpSession page, String url) async {
  final loaded = page.events
      .firstWhere((event) => event.method == 'Page.loadEventFired')
      .timeout(_patience);
  unawaited(loaded.then((_) {}, onError: (_) {}));
  final went = await page.call('Page.navigate', {'url': url}, _patience);
  if (went['errorText'] case final Object why) throw CdpError('$why');
  // Another place in the page that is open (`#/list`) loads nothing by itself.
  if (went['loaderId'] == null) await page.call('Page.reload', {}, _patience);
  await loaded;
  await page.evaluate(_settled);
}

Future<List<Finding>> _look(
  CdpSession page,
  View view,
  String url,
  List<String> scenes,
  String script,
  Set<String>? only,
) async {
  await page.call('Emulation.setDeviceMetricsOverride', {
    'width': view.width,
    'height': 800,
    'deviceScaleFactor': 1,
    'mobile': false,
  });
  await page.call('Emulation.setEmulatedMedia', {
    'features': [
      {'name': 'prefers-color-scheme', 'value': view.scheme},
      {'name': 'prefers-reduced-motion', 'value': 'reduce'},
    ],
  });
  final checks = [
    for (final check in view.checks)
      if (only?.contains(check) ?? true) check,
  ];
  final found = <Finding>[];
  for (final scene in ['', ...scenes]) {
    await _open(page, url);
    if (scene.isNotEmpty) {
      await page.evaluate('(async () => { $scene })()');
      await page.evaluate(_settled);
    }
    // A page that is an image for the screen reader has nothing to measure.
    await page.evaluate('$script;0');
    for (final one in await _run(page, checks)) {
      found.add((
        rule: '${one['rule']}',
        where: '${one['where']}',
        what: '${one['what']}',
      ));
    }
  }
  return found;
}

Future<List<Map<String, Object?>>> _run(
  CdpSession page,
  List<String> checks,
) async {
  final said = await page.call('Runtime.evaluate', {
    'expression': '__wcag(${jsonEncode(checks)})',
    'returnByValue': true,
    'awaitPromise': true,
  }, _patienceOfChecks);
  final result = said['result']! as Map<String, Object?>;
  if (said['exceptionDetails'] != null) {
    throw CdpError('the checks broke: ${result['description']}'.split('\n')[0]);
  }
  return (result['value']! as List<Object?>).cast<Map<String, Object?>>();
}

/// What fails on each of [urls], under `<url> (<view>)`. Only the checks
/// [only] run, if given; [scenes] are scripts that open more of a page.
Future<Map<String, List<Finding>>> auditPages(
  List<String> urls, {
  required Directory scripts,
  List<String> scenes = const [],
  Set<String>? only,
  String browser = '/usr/local/bin/chromium',
  int sessions = 3,
}) async {
  final script = [
    for (final name in ['axe.min.js', 'audit.js'])
      File('${scripts.path}/$name').readAsStringSync(),
  ].join('\n');
  final chromium = await Chromium.start(
    executable: browser,
    // A page under test may not ask the outside for anything it can do without.
    flags: const ['--hide-scrollbars'],
  );
  final work = [
    for (final url in urls)
      for (final view in views) (url, view),
  ];
  final results = <String, List<Finding>>{
    for (final (url, view) in work) '$url (${view.name})': [],
  };
  var next = 0;
  Future<void> worker() async {
    final page = await chromium.newPage();
    for (final (method, params) in const [
      ('Page.enable', <String, Object?>{}),
      ('Runtime.enable', <String, Object?>{}),
      ('Page.setBypassCSP', {'enabled': true}),
      ('Emulation.setFocusEmulationEnabled', {'enabled': true}),
    ]) {
      await page.call(method, params);
    }
    while (next < work.length) {
      final (url, view) = work[next++];
      try {
        results['$url (${view.name})'] = await _look(
          page,
          view,
          url,
          scenes,
          script,
          only,
        );
      } on Exception catch (error) {
        results['$url (${view.name})'] = [
          (rule: 'load', where: url, what: '$error'),
        ];
      }
    }
  }

  try {
    await Future.wait([for (var i = 0; i < sessions; i++) worker()]);
  } finally {
    await chromium.stop();
  }
  return results;
}
