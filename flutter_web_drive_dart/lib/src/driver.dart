import 'dart:io';

import 'package:flutter_web_drive/src/actions.dart';
import 'package:flutter_web_drive/src/browser.dart';
import 'package:flutter_web_drive/src/errors.dart';
import 'package:flutter_web_drive/src/page.dart';
import 'package:flutter_web_drive/src/page_js.dart';
import 'package:flutter_web_drive/src/semantics.dart';
import 'package:flutter_web_drive/src/state.dart';
import 'package:python_compat/python_compat.dart';

/// One verb ends inside the 60 s that an agent has per call, its screenshot
/// included.
const double maxWait = 50;

/// The verbs for one named app. [start] writes the port down; the others
/// attach to the browser there. The command and the MCP server only call this.
class Driver {
  /// Creates the driver of [app]; [cdpPort] wins over the saved port.
  Driver(
    this.app, {
    this.cdpPort,
    PythonPath? root,
    this.browserPatience = 15,
    this.bootPatience = 30,
  }) : root = root ?? artefactRoot(Platform.environment);

  /// The name of its state and of its folder.
  final String app;

  /// The port of the browser, when it is not the saved one.
  final int? cdpPort;

  /// The folder of all apps.
  final PythonPath root;

  /// Seconds until a new browser must answer.
  final double browserPatience;

  /// Seconds until Flutter must have booted.
  final double bootPatience;

  Future<T> _onPage<T>(
    Future<T> Function(DrivenPage page) act, {
    int? port,
  }) async {
    final at = port ?? cdpPort ?? loadState(root, app)?.cdpPort;
    if (at == null) {
      throw DriveError(
        'connect',
        'no running browser for app ${pythonReprOf(app)}; run start first',
        exitBrowser,
      );
    }
    final page = await DrivenPage.attach(at);
    try {
      return await act(page);
    } finally {
      await page.close();
    }
  }

  Future<String> _booted(DrivenPage page) async {
    final clock = Stopwatch()..start();
    while (!pythonTruthOf(await page.evaluate(flutterReadyJs))) {
      if (clock.elapsed >= secondsLong(bootPatience)) {
        throw DriveError(
          'start',
          'Flutter never booted within ${pythonGeneral(bootPatience)}s; '
              'see `console`',
        );
      }
      await Future<void>.delayed(pollEvery);
    }
    await page.nodes();
    final (width, height) = await page.viewport();
    return 'viewport ${width}x$height';
  }

  /// Launches the headless browser on [url], or uses the one that runs.
  Future<String> start({
    required String url,
    required String profile,
    required int cdpPort,
    String? unit,
    String size = '1400x1000',
  }) async {
    final name = (unit ?? '').isEmpty ? 'fwd-$app' : unit!;
    final dims = parseSize(size);
    final folder = PythonPath(profile).text;
    final state = (unit: name, cdpPort: cdpPort, url: url, profile: folder);
    final active = await runQuietly([
      ...['systemctl', '--user', 'is-active', '--quiet', name],
    ]);
    if (active == 0) {
      return await _onPage(port: cdpPort, (page) async {
        saveState(root, app, state);
        if (!'${await page.evaluate('location.href')}'.startsWith(url)) {
          await page.call('Page.navigate', {'url': url});
        }
        return 'reused $name: $url on CDP $cdpPort, ${await _booted(page)}';
      });
    }
    if (await DrivenPage.probe(cdpPort) != null) {
      throw DriveError(
        'start',
        'CDP port $cdpPort is already in use by another browser',
        exitUnsafe,
      );
    }
    try {
      Directory(folder).createSync(recursive: true);
    } on FileSystemException catch (error) {
      throw DriveError(
        'start',
        'cannot make $folder: ${error.osError?.message ?? error.message}',
        exitUsage,
      );
    }
    await runQuietly(['systemctl', '--user', 'reset-failed', name]);
    final launched = await runQuietly(
      unitCommand(
        name,
        chromiumCommand(
          url: url,
          profile: folder,
          cdpPort: cdpPort,
          size: dims,
        ),
      ),
    );
    if (launched != 0) {
      throw DriveError('start', 'systemd-run exited $launched', exitBrowser);
    }
    final clock = Stopwatch()..start();
    while (await DrivenPage.probe(cdpPort) == null) {
      if (clock.elapsed >= secondsLong(browserPatience)) {
        throw DriveError(
          'start',
          'CDP port $cdpPort never answered; journalctl --user -u $name',
          exitBrowser,
        );
      }
      await Future<void>.delayed(pollEvery);
    }
    saveState(root, app, state);
    return await _onPage(
      port: cdpPort,
      (page) async =>
          'started $name: $url on CDP $cdpPort, ${await _booted(page)}',
    );
  }

  /// Stops the browser, keeps its profile, and forgets the state.
  Future<String> stop() async {
    final unit = loadState(root, app)?.unit ?? 'fwd-$app';
    await runQuietly(['systemctl', '--user', 'stop', unit]);
    clearState(root, app);
    return 'stopped $unit';
  }

  PythonPath _picture(String kind) =>
      root / app / '$kind-${stamp(DateTime.now())}.png';

  /// A screenshot to [out], or to a new file in the folder of the app.
  Future<String> shot({String? out, int minColours = 0}) => _onPage(
    (page) => page.screenshot(
      out == null ? _picture('shot') : PythonPath(out),
      minColours: minColours,
    ),
  );

  /// The semantics tree as a short list.
  Future<String> tree({String? filter, bool all = false, String? row}) =>
      _onPage(
        (page) async =>
            formatTree(await page.nodes(), filter: filter, all: all, row: row),
      );

  /// Clicks the node that [label] names.
  Future<String> tap(String label, {bool contains = false}) =>
      _onPage((page) => page.tap(label, contains: contains));

  /// Clicks at a point.
  Future<String> tapAt(double x, double y) =>
      _onPage((page) => page.tapAt(x, y));

  /// Types [value] into the focused field.
  Future<String> text(String value) =>
      _onPage((page) => page.insertText(value));

  /// Presses one named key.
  Future<String> key(String name) => _onPage((page) => page.pressKey(name));

  /// Turns the mouse wheel.
  Future<String> scroll(double dx, double dy, {(double, double)? at}) =>
      _onPage((page) => page.scroll(dx, dy, at: at));

  /// Waits for a label, or for its end with [gone].
  Future<String> wait(
    String label, {
    double timeout = 10,
    bool contains = false,
    bool gone = false,
    String? flag,
    String? row,
  }) {
    if (timeout > maxWait) {
      throw DriveError(
        'wait',
        '--timeout must be <= ${pythonGeneral(maxWait)} s '
            '(one call stays under the 60 s cap)',
        exitUsage,
      );
    }
    return _onPage(
      (page) => page.waitFor(
        label,
        timeout: timeout,
        contains: contains,
        gone: gone,
        flag: flag,
        row: row,
        snap: () async {
          final out = _picture('wait-timeout');
          await page.screenshot(out);
          return out.text;
        },
      ),
    );
  }

  /// The value of [expression] in the page, as JSON.
  Future<String> eval(String expression) => _onPage(
    (page) async => pythonJsonEncode(await page.evaluate(expression)),
  );

  /// The last errors of the console; with [failOnError] any is a failure.
  Future<String> console({
    int limit = 20,
    bool warnings = false,
    bool failOnError = false,
  }) async {
    final (text, errors) = await _onPage(
      (page) => page.console(limit: limit, warnings: warnings),
    );
    if (failOnError && errors > 0) {
      throw DriveError('console', '$errors console error(s):\n$text');
    }
    return text;
  }
}
