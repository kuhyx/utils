/// A hidden X server with two monitors, and a client of it that takes the
/// input like any other program.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

typedef _P = Pointer<Void>;

final class _Resources extends Struct {
  @UnsignedLong()
  external int time;
  @UnsignedLong()
  external int configTime;
  @Int()
  external int crtcCount;
  external Pointer<UnsignedLong> crtcs;
  @Int()
  external int outputCount;
  external Pointer<UnsignedLong> outputs;
  @Int()
  external int modeCount;
  // Each mode starts with its number; only the first one is read.
  external Pointer<UnsignedLong> modes;
}

final DynamicLibrary _x = DynamicLibrary.open('libX11.so.6');
final DynamicLibrary _randr = DynamicLibrary.open('libXrandr.so.2');

final _P Function(int, int) _calloc = DynamicLibrary.process()
    .lookupFunction<_P Function(Size, Size), _P Function(int, int)>('calloc');
final void Function(_P) _free = DynamicLibrary.process()
    .lookupFunction<Void Function(_P), void Function(_P)>('free');

final _P Function(_P) _open = _x
    .lookupFunction<_P Function(_P), _P Function(_P)>('XOpenDisplay');
final int Function(_P) _root = _x
    .lookupFunction<UnsignedLong Function(_P), int Function(_P)>(
      'XDefaultRootWindow',
    );
final int Function(_P, int) _sync = _x
    .lookupFunction<Int Function(_P, Int), int Function(_P, int)>('XSync');
final int Function(_P) _close = _x
    .lookupFunction<Int Function(_P), int Function(_P)>('XCloseDisplay');
final int Function(_P, int, int, int, int, int, int, int, int) _newWindow = _x
    .lookupFunction<
      UnsignedLong Function(
        _P,
        UnsignedLong,
        Int,
        Int,
        UnsignedInt,
        UnsignedInt,
        UnsignedInt,
        UnsignedLong,
        UnsignedLong,
      ),
      int Function(_P, int, int, int, int, int, int, int, int)
    >('XCreateSimpleWindow');
final int Function(_P, int) _map = _x
    .lookupFunction<Int Function(_P, UnsignedLong), int Function(_P, int)>(
      'XMapWindow',
    );
final int Function(_P, int, int, int) _sendKeys = _x
    .lookupFunction<
      Int Function(_P, UnsignedLong, Int, UnsignedLong),
      int Function(_P, int, int, int)
    >('XSetInputFocus');
final int Function(_P, int, int, int, int, int) _grabKeys = _x
    .lookupFunction<
      Int Function(_P, UnsignedLong, Int, Int, Int, UnsignedLong),
      int Function(_P, int, int, int, int, int)
    >('XGrabKeyboard');
final int Function(_P, int, int, int, int, int, int, int, int) _grabMouse = _x
    .lookupFunction<
      Int Function(
        _P,
        UnsignedLong,
        Int,
        UnsignedInt,
        Int,
        Int,
        UnsignedLong,
        UnsignedLong,
        UnsignedLong,
      ),
      int Function(_P, int, int, int, int, int, int, int, int)
    >('XGrabPointer');
final int Function(_P, int) _freeKeys = _x
    .lookupFunction<Int Function(_P, UnsignedLong), int Function(_P, int)>(
      'XUngrabKeyboard',
    );
final int Function(_P, int) _freeMouse = _x
    .lookupFunction<Int Function(_P, UnsignedLong), int Function(_P, int)>(
      'XUngrabPointer',
    );
final Pointer<_Resources> Function(_P, int) _resources = _randr
    .lookupFunction<
      Pointer<_Resources> Function(_P, UnsignedLong),
      Pointer<_Resources> Function(_P, int)
    >('XRRGetScreenResources');
final void Function(Pointer<_Resources>) _freeResources = _randr
    .lookupFunction<
      Void Function(Pointer<_Resources>),
      void Function(Pointer<_Resources>)
    >('XRRFreeScreenResources');
final void Function(_P, int, int) _addMode = _randr
    .lookupFunction<
      Void Function(_P, UnsignedLong, UnsignedLong),
      void Function(_P, int, int)
    >('XRRAddOutputMode');
final int Function(
  _P,
  Pointer<_Resources>,
  int,
  int,
  int,
  int,
  int,
  int,
  Pointer<UnsignedLong>,
  int,
)
_setCrtc = _randr
    .lookupFunction<
      Int Function(
        _P,
        Pointer<_Resources>,
        UnsignedLong,
        UnsignedLong,
        Int,
        Int,
        UnsignedLong,
        UnsignedShort,
        Pointer<UnsignedLong>,
        Int,
      ),
      int Function(
        _P,
        Pointer<_Resources>,
        int,
        int,
        int,
        int,
        int,
        int,
        Pointer<UnsignedLong>,
        int,
      )
    >('XRRSetCrtcConfig');

/// Looks at [isTrue] until it is, for at most [limit].
Future<bool> becomes(
  FutureOr<bool> Function() isTrue, {
  Duration limit = const Duration(seconds: 20),
}) async {
  final spent = Stopwatch()..start();
  while (!await isTrue()) {
    if (spent.elapsed > limit) return false;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  return true;
}

/// One client of the X server. Its calls are answered before they return.
class XClient {
  /// Talks with the server [display], whose monitors are [width] wide.
  new(String display, {this.width = HiddenScreen.width}) {
    final name = [...utf8.encode(display), 0];
    final text = _calloc(name.length, 1);
    text.cast<Uint8>().asTypedList(name.length).setAll(0, name);
    _link = _open(text);
    _free(text);
    if (_link == nullptr) throw StateError('no X server at $display');
  }

  late final _P _link;

  /// How wide each monitor is.
  final int width;

  /// Opens a tiny window in the corner that has the focus, as the program has
  /// that somebody works in when a lock comes. Without one the keys go to the
  /// window under the mouse, and so to a lock that cannot even take them.
  void work() {
    final window = _newWindow(_link, _root(_link), 0, 0, 1, 1, 0, 0, 0);
    _map(_link, window);
    // X gives the focus only to a window that is on the screen.
    _sync(_link, 0);
    _sendKeys(_link, window, 1, 0);
    _sync(_link, 0);
  }

  /// Takes the keyboard and the mouse; says which of them it got.
  ({bool keys, bool mouse}) take() {
    final root = _root(_link);
    final keys = _grabKeys(_link, root, 0, 1, 1, 0);
    final mouse = _grabMouse(_link, root, 0, 4, 1, 1, 0, 0, 0);
    _sync(_link, 0);
    return (keys: keys == 0, mouse: mouse == 0);
  }

  /// Gives both back.
  void letGo() {
    _freeKeys(_link, 0);
    _freeMouse(_link, 0);
    _sync(_link, 0);
  }

  /// Whether another program has both, or neither: null for one of them.
  bool? get isHeld {
    final (:keys, :mouse) = take();
    letGo();
    return keys == mouse ? !keys : null;
  }

  /// Plugs the monitor [index] in or out: 0 is on the left, 1 on the right.
  void plug(int index, {required bool on}) {
    final all = _resources(_link, _root(_link));
    try {
      final mode = all.ref.modes.value;
      final output = all.ref.outputs + index;
      // The second one comes without any mode.
      if (on) _addMode(_link, output.value, mode);
      final failed = _setCrtc(
        _link,
        all,
        all.ref.crtcs[index],
        0,
        on ? index * width : 0,
        0,
        on ? mode : 0,
        1,
        on ? output : nullptr,
        on ? 1 : 0,
      );
      _sync(_link, 0);
      if (failed != 0) throw StateError('monitor $index: X said $failed');
    } finally {
      _freeResources(all);
    }
  }

  /// Ends the talk.
  void close() => _close(_link);
}

/// An Xvfb of its own, with the left monitor on and the right one dark. Another
/// program has the focus.
class HiddenScreen {
  new _(this._server, this.display, int width)
    : other = XClient(display, width: width);

  /// Starts one, on a number that is free. Each monitor is [width] x [height].
  static Future<HiddenScreen> start({
    int width = HiddenScreen.width,
    int height = HiddenScreen.height,
  }) async {
    // The number comes on the standard output, as Dart passes no other pipe.
    final server = await Process.start('Xvfb', [
      '-displayfd', '1', '-screen', '0', //
      '${2 * width}x${height}x24',
      '-crtcs', '2@${width}x$height',
    ]);
    server.stderr.drain<void>().ignore();
    final number = await server.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first;
    final screen = HiddenScreen._(server, ':$number', width);
    // It starts in the middle, on the dark monitor, where a real one never is.
    // Tk gives no keys to a window that the mouse is not over.
    await screen._run('xdotool', ['mousemove', '100', '100']);
    screen._bare = await screen._underMouse();
    screen.other.work();
    return screen;
  }

  /// How wide a monitor is when nothing is said.
  static const width = 1152;

  /// How tall a monitor is when nothing is said.
  static const height = 1024;

  final Process _server;
  late final String _bare;

  /// The name of the screen, as `:5`.
  final String display;

  /// Another program on this screen.
  final XClient other;

  Future<String> _run(String program, List<String> args) async {
    final result = await Process.run(
      program,
      args,
      environment: {'DISPLAY': display},
    );
    if (result.exitCode != 0) {
      throw StateError('$program $args: ${result.stderr}');
    }
    return '${result.stdout}';
  }

  /// The window under the mouse; the bare screen counts as one.
  Future<String> _underMouse() async =>
      LineSplitter.split(await _run('xdotool', ['getmouselocation', '--shell']))
          .firstWhere((line) => line.startsWith('WINDOW='));

  /// Whether a lock is under the mouse.
  Future<bool> isCovered() async => await _underMouse() != _bare;

  /// Whether Ctrl+Alt+F1 and the rest are off.
  Future<bool> consolesOff() async =>
      (await _run('setxkbmap', ['-query'])).contains('srvrkeys:none');

  /// Loads the keymap anew without options, as a new keyboard does.
  Future<void> resetKeymap() => _run('setxkbmap', ['-option', '']);

  /// Types [word] and Enter.
  Future<void> type(String word) async {
    await _run('xdotool', ['type', '--delay', '40', word]);
    await _run('xdotool', ['key', 'Return']);
  }

  /// Clicks. The mouse comes from beside the place: Tk only sees a button
  /// under a mouse that moved onto it.
  Future<void> click((int, int) at) => _run('xdotool', [
    'mousemove', '${at.$1 - 30}', '${at.$2 - 30}', 'sleep', '0.15', //
    'mousemove', '${at.$1}', '${at.$2}', 'sleep', '0.15', 'click', '1',
  ]);

  /// Ends the server under the programs that are still on it.
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    // Before the server: Xlib ends the whole program when it loses its server.
    other.close();
    _server.kill(ProcessSignal.sigkill);
    await _server.exitCode;
  }

  bool _stopped = false;
}
