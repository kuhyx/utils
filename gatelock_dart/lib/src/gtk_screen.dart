/// The real X server, over GTK's own connection.
///
/// X gives the keys to the client that took them, and Flutter reads its keys
/// from GTK. Flutter runs Dart on GTK's thread, so GTK may be called from
/// here. The names are looked up at the first call: a program without GTK may
/// import this file and must not call it.
library;

import 'dart:ffi';

import 'package:gatelock/src/x_screen.dart';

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
}

final class _OutputInfo extends Struct {
  @UnsignedLong()
  external int time;
  @UnsignedLong()
  external int crtc;
  external Pointer<Uint8> name;
  @Int()
  external int nameLength;
  @UnsignedLong()
  external int widthMm;
  @UnsignedLong()
  external int heightMm;
  @UnsignedShort()
  external int connection;
}

final class _CrtcInfo extends Struct {
  @UnsignedLong()
  external int time;
  @Int()
  external int x;
  @Int()
  external int y;
  @UnsignedInt()
  external int width;
  @UnsignedInt()
  external int height;
  @UnsignedLong()
  external int mode;
}

@Native<Pointer<_P> Function()>(symbol: 'gtk_window_list_toplevels')
external Pointer<_P> _toplevels();

final class _Attributes extends Struct {
  @Array(5)
  external Array<Int> place;
  @Int()
  external int depth;
  external _P visual;
  @UnsignedLong()
  external int root;
  @Array(4)
  external Array<Int> kind;
  @Array(2)
  external Array<UnsignedLong> planes;
  @Int()
  external int saveUnder;
  @UnsignedLong()
  external int colours;
  @Int()
  external int coloursIn;
  @Int()
  external int mapState;
  @Array(3)
  external Array<Long> masks;
  @Int()
  external int unmanaged;
  external _P screen;
}

@Native<_P Function(_P)>(symbol: 'gtk_widget_get_window')
external _P _windowOf(_P a);

@Native<Void Function(_P)>(symbol: 'gtk_widget_show')
external void _show(_P a);

@Native<Void Function(_P)>(symbol: 'gtk_widget_hide')
external void _hide(_P a);

@Native<Void Function(_P)>(symbol: 'gdk_window_raise')
external void _raise(_P a);

@Native<Void Function(_P, Int, Int, Int, Int)>(symbol: 'gdk_window_move_resize')
external void _place(_P a, int b, int c, int d, int e);

@Native<Void Function(_P, Int, Int)>(symbol: 'gtk_window_resize')
external void _resize(_P a, int b, int c);

@Native<_P Function()>(symbol: 'gdk_x11_get_default_xdisplay')
external _P _display();

@Native<UnsignedLong Function()>(symbol: 'gdk_x11_get_default_root_xwindow')
external int _root();

@Native<UnsignedLong Function(_P)>(symbol: 'gdk_x11_window_get_xid')
external int _xid(_P a);

@Native<Void Function()>(symbol: 'gdk_error_trap_push')
external void _trap();

@Native<Int Function()>(symbol: 'gdk_error_trap_pop')
external int _untrap();

@Native<Int Function(_P, Int)>(symbol: 'XDisplayWidth')
external int _screenWidth(_P a, int b);

@Native<Int Function(_P, Int)>(symbol: 'XDisplayHeight')
external int _screenHeight(_P a, int b);

/// The events of one device, for XInput 2.
final class _DeviceEvents extends Struct {
  @Int()
  external int device;
  @Int()
  external int length;
  external Pointer<Uint8> bits;
}

@Native<_P Function()>(symbol: 'gdk_display_get_default')
external _P _gdkDisplay();

@Native<_P Function(_P)>(symbol: 'gdk_display_get_default_seat')
external _P _seat(_P a);

@Native<_P Function(_P)>(symbol: 'gdk_seat_get_keyboard')
external _P _keyboardOf(_P a);

@Native<Int Function(_P)>(symbol: 'gdk_x11_device_get_id')
external int _deviceId(_P a);

@Native<
  Int Function(
    _P,
    Int,
    UnsignedLong,
    UnsignedLong,
    UnsignedLong,
    Int,
    Int,
    Int,
    Pointer<_DeviceEvents>,
  )
>(symbol: 'XIGrabDevice')
external int _grabDevice(
  _P a,
  int b,
  int c,
  int d,
  int e,
  int f,
  int g,
  int h,
  Pointer<_DeviceEvents> i,
);

@Native<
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
  )
>(symbol: 'XGrabPointer')
external int _grabMouse(
  _P a,
  int b,
  int c,
  int d,
  int e,
  int f,
  int g,
  int h,
  int i,
);

@Native<Int Function(_P, Int, UnsignedLong)>(symbol: 'XIUngrabDevice')
external int _freeDevice(_P a, int b, int c);

@Native<Int Function(_P, UnsignedLong)>(symbol: 'XUngrabPointer')
external int _freeMouse(_P a, int b);

@Native<Pointer<_Resources> Function(_P, UnsignedLong)>(
  symbol: 'XRRGetScreenResourcesCurrent',
)
external Pointer<_Resources> _resources(_P a, int b);

@Native<Void Function(Pointer<_Resources>)>(symbol: 'XRRFreeScreenResources')
external void _freeResources(Pointer<_Resources> a);

@Native<Pointer<_OutputInfo> Function(_P, Pointer<_Resources>, UnsignedLong)>(
  symbol: 'XRRGetOutputInfo',
)
external Pointer<_OutputInfo> _output(_P a, Pointer<_Resources> b, int c);

@Native<Void Function(Pointer<_OutputInfo>)>(symbol: 'XRRFreeOutputInfo')
external void _freeOutput(Pointer<_OutputInfo> a);

@Native<Pointer<_CrtcInfo> Function(_P, Pointer<_Resources>, UnsignedLong)>(
  symbol: 'XRRGetCrtcInfo',
)
external Pointer<_CrtcInfo> _crtc(_P a, Pointer<_Resources> b, int c);

@Native<Void Function(Pointer<_CrtcInfo>)>(symbol: 'XRRFreeCrtcInfo')
external void _freeCrtc(Pointer<_CrtcInfo> a);

@Native<UnsignedLong Function(_P, UnsignedLong)>(symbol: 'XRRGetOutputPrimary')
external int _primary(_P a, int b);

@Native<Int Function(_P, UnsignedLong, Int, UnsignedLong)>(
  symbol: 'XSetInputFocus',
)
external int _sendKeys(_P a, int b, int c, int d);

@Native<
  Int Function(
    _P,
    UnsignedLong,
    Pointer<UnsignedLong>,
    Pointer<UnsignedLong>,
    Pointer<Pointer<UnsignedLong>>,
    Pointer<UnsignedInt>,
  )
>(symbol: 'XQueryTree')
external int _tree(
  _P a,
  int b,
  Pointer<UnsignedLong> c,
  Pointer<UnsignedLong> d,
  Pointer<Pointer<UnsignedLong>> e,
  Pointer<UnsignedInt> f,
);

@Native<Int Function(_P, UnsignedLong, Pointer<Pointer<Uint8>>)>(
  symbol: 'XGetClassHint',
)
external int _class(_P a, int b, Pointer<Pointer<Uint8>> c);

@Native<Int Function(_P, UnsignedLong, Pointer<_Attributes>)>(
  symbol: 'XGetWindowAttributes',
)
external int _attributes(_P a, int b, Pointer<_Attributes> c);

@Native<Int Function(_P, UnsignedLong)>(symbol: 'XRaiseWindow')
external int _lift(_P a, int b);

@Native<Int Function(_P)>(symbol: 'XFree')
external int _freeX(_P a);

@Native<Pointer<Uint8> Function(Size, Size)>(symbol: 'calloc')
external Pointer<Uint8> _allocate(int a, int b);

@Native<Void Function(Pointer<Uint8>)>(symbol: 'free')
external void _freeRoom(Pointer<Uint8> a);

// Only a real X server can answer it: a nested one, in the window's own test.
// coverage:ignore-start
/// The X server GTK is connected to.
class GtkXScreen implements XScreen {
  /// The window the runner made.
  new() : _window = _toplevels().value;

  final _P _window;

  /// Runs [body]; true when X refused nothing. Without this GTK ends the
  /// program at the first refusal, and the lock with it.
  bool _checked(void Function() body) {
    _trap();
    try {
      body();
    } finally {
      _refused = _untrap() != 0;
    }
    return !_refused;
  }

  bool _refused = false;

  @override
  List<Monitor>? monitors() {
    final found = <Monitor>[];
    var answered = true;
    final clean = _checked(() {
      final display = _display();
      final root = _root();
      final all = _resources(display, root);
      if (all == nullptr) {
        answered = false;
        return;
      }
      final primary = _primary(display, root);
      for (var i = 0; i < all.ref.outputCount; i++) {
        final id = all.ref.outputs[i];
        final info = _output(display, all, id);
        if (info == nullptr) {
          answered = false;
          continue;
        }
        // Connected without a mode is a dark monitor: nothing to draw on.
        if (info.ref.connection == 0 && info.ref.crtc != 0) {
          final crtc = _crtc(display, all, info.ref.crtc);
          if (crtc == nullptr) {
            answered = false;
          } else {
            final _CrtcInfo(:x, :y, :width, :height, :mode) = crtc.ref;
            if (mode != 0) {
              found.add((
                name: String.fromCharCodes(
                  info.ref.name.asTypedList(info.ref.nameLength),
                ),
                area: (left: x, top: y, width: width, height: height),
                primary: id == primary,
              ));
            }
            _freeCrtc(crtc);
          }
        }
        _freeOutput(info);
      }
      _freeResources(all);
    });
    return clean && answered ? found : null;
  }

  @override
  void cover({required bool raise}) => _checked(() {
    final width = _screenWidth(_display(), 0);
    final height = _screenHeight(_display(), 0);
    _resize(_window, width, height);
    _show(_window);
    _place(_windowOf(_window), 0, 0, width, height);
    if (raise) _raise(_windowOf(_window));
  });

  @override
  void raise() => _checked(() => _raise(_windowOf(_window)));

  @override
  void corner(Area area) => _checked(() {
    final (:left, :top, :width, :height) = area;
    _resize(_window, width, height);
    _show(_window);
    _place(_windowOf(_window), left, top, width, height);
    _raise(_windowOf(_window));
  });

  @override
  bool grab() {
    var held = false;
    final clean = _checked(() {
      final window = _xid(_windowOf(_window));
      // 1, 1, 1: our own widgets get their events, and nothing is frozen.
      // 0x4c: button down, button up, movement.
      held =
          _grabKeys(window) &&
          _grabMouse(_display(), window, 1, 0x4c, 1, 1, 0, 0, 0) == 0;
    });
    return clean && held;
  }

  /// The keyboard, as XInput 2 knows it.
  int get _keyboard => _deviceId(_keyboardOf(_seat(_gdkDisplay())));

  /// Takes the keyboard for [window].
  ///
  /// By XInput 2, for GTK hears nothing else. XGrabKeyboard takes the keys as
  /// well, but while another window has the focus it hands them over as core
  /// events: GTK drops those, and nobody can type.
  bool _grabKeys(int window) {
    final room = _allocate(1, sizeOf<_DeviceEvents>() + 1);
    try {
      // Key down (2) and key up (3).
      final bits = (room + sizeOf<_DeviceEvents>())..value = 1 << 2 | 1 << 3;
      final keyboard = _keyboard;
      final events = room.cast<_DeviceEvents>()
        ..ref.device = keyboard
        ..ref.length = 1
        ..ref.bits = bits;
      return _grabDevice(_display(), keyboard, window, 0, 0, 1, 1, 1, events) ==
          0;
    } finally {
      _freeRoom(room);
    }
  }

  @override
  void ungrab() => _checked(() {
    _freeDevice(_display(), _keyboard, 0);
    _freeMouse(_display(), 0);
  });

  // 1: with the window gone the root gets the keys. 0: now.
  @override
  void focus() =>
      _checked(() => _sendKeys(_display(), _xid(_windowOf(_window)), 1, 0));

  @override
  List<String> raisePrompts() {
    final names = <String>[];
    final clean = _checked(() {
      final display = _display();
      // A window manager puts its own frame around a window: look inside too.
      for (final top in _children(display, _root())) {
        for (final id in [top, ..._children(display, top)]) {
          final name = _promptName(display, id);
          if (name == null) continue;
          names.add(name);
          _lift(display, top);
        }
      }
    });
    return clean ? names : const [];
  }

  /// The windows directly inside [parent], the lowest first.
  List<int> _children(_P display, int parent) {
    final room = _allocate(1, 40);
    final list = room.cast<Pointer<UnsignedLong>>();
    // Four answers of eight bytes: the windows, the root, the parent, a count.
    final ids = (room + 8).cast<UnsignedLong>();
    final count = (room + 24).cast<UnsignedInt>();
    try {
      final found = _tree(display, parent, ids, ids + 1, list, count);
      if (found == 0 || list.value == nullptr) return const [];
      final all = [...list.value.cast<Uint64>().asTypedList(count.value)];
      _freeX(list.value.cast());
      return all;
    } finally {
      _freeRoom(room);
    }
  }

  /// The name of the window [id] when it is a password prompt that can be
  /// seen, else null.
  String? _promptName(_P display, int id) {
    final room = _allocate(1, 16);
    final names = room.cast<Pointer<Uint8>>();
    try {
      if (_class(display, id, names) == 0) return null;
      final texts = [_text(names[0]), _text(names[1])];
      _freeX(names[0].cast());
      _freeX(names[1].cast());
      return isPrompt(texts) && _visible(display, id) ? texts.first : null;
    } finally {
      _freeRoom(room);
    }
  }

  bool _visible(_P display, int id) {
    final room = _allocate(1, sizeOf<_Attributes>());
    try {
      final all = room.cast<_Attributes>();
      // 2: this window and all it is in are on the screen.
      return _attributes(display, id, all) != 0 && all.ref.mapState == 2;
    } finally {
      _freeRoom(room);
    }
  }

  String _text(Pointer<Uint8> chars) {
    if (chars == nullptr) return '';
    var length = 0;
    while (chars[length] != 0) {
      length++;
    }
    return String.fromCharCodes(chars.asTypedList(length));
  }

  @override
  void hide() => _checked(() => _hide(_window));
}
// coverage:ignore-end
