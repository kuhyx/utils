import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';

import 'package:tray_icon/src/gtk.dart';
import 'package:tray_icon/src/tray_look.dart';

/// An icon in the tray.
///
/// The loop of GTK blocks its thread, so it has an isolate of its own. This
/// side stays free: it may wait for a program or for the network.
final class TrayIcon {
  new _(this._gtk, this._show, this._quit);

  /// Puts the icon up. [name] is what the bar sorts by and screen readers say.
  ///
  /// Throws a [StateError] when GTK or the screen is missing.
  static Future<TrayIcon> start(String name, TrayLook look) async {
    final inbox = ReceivePort();
    await Isolate.spawn(
      _runGtk,
      (inbox.sendPort, name, jsonEncode(look)),
      onError: inbox.sendPort,
      onExit: inbox.sendPort,
      debugName: 'tray icon',
    );
    final ready = Completer<TrayIcon>();
    TrayIcon? icon;
    inbox.listen((message) {
      switch (message) {
        case (final int show, final int quit):
          icon = TrayIcon._(Gtk(), .fromAddress(show), .fromAddress(quit));
          ready.complete(icon);
        case '':
          icon?._clicks.add(null);
        case final String id:
          icon?._picks.add(id);
        case [final Object error, final Object? stack]:
          final failure = StateError('the tray icon broke: $error\n$stack');
          if (ready.isCompleted) {
            icon!._picks.addError(failure);
          } else {
            ready.completeError(failure);
          }
        case null:
          inbox.close();
          icon?._end();
      }
    });
    return await ready.future;
  }

  final Gtk _gtk;
  final Pointer<NativeFunction<Idle>> _show;
  final Pointer<NativeFunction<Idle>> _quit;
  final _clicks = StreamController<void>.broadcast();
  final _picks = StreamController<String>.broadcast();
  final _done = Completer<void>();
  bool _isClosing = false;

  /// A left click.
  Stream<void> get clicks => _clicks.stream;

  /// The id of each menu line he clicked. Carries the error if GTK broke.
  Stream<String> get picks => _picks.stream;

  /// Completes when the icon is gone.
  Future<void> get done => _done.future;

  /// Shows [look] from now on.
  void show(TrayLook look) {
    if (_isClosing) return;
    _gtk.idleAdd(_show, _gtk.give(jsonEncode(look)).cast());
  }

  /// Takes the icon away.
  Future<void> close() {
    if (!_isClosing) {
      _isClosing = true;
      _gtk.idleAdd(_quit, nullptr);
    }
    return done;
  }

  void _end() {
    _isClosing = true;
    unawaited(_clicks.close());
    unawaited(_picks.close());
    _done.complete();
  }
}

void _runGtk((SendPort, String, String) start) {
  final (port, name, look) = start;
  final gtk = Gtk();
  if (gtk.initCheck(nullptr, nullptr) == 0) {
    throw StateError('no screen for the tray icon');
  }
  _GtkSide(gtk, port, name).run(look);
}

/// What runs on the thread of GTK.
final class _GtkSide {
  new(this._gtk, this._port, String name) : _icon = _gtk.newIcon() {
    _gtk
      ..withText(name, (text) => _gtk.setTitle(_icon, text))
      ..withText(name, (text) => _gtk.setName(_icon, text));
  }

  final Gtk _gtk;
  final SendPort _port;
  final Ref _icon;
  late TrayLook _look;
  Ref _menu = nullptr;

  /// The lines of [_menu]: a newer look must not change what a click means.
  List<TrayItem> _open = const [];

  void run(String look) {
    _apply(look);
    final click = NativeCallable<Plain>.isolateLocal(
      (Ref _, Ref _) => _port.send(''),
    );
    final popup = NativeCallable<Popup>.isolateLocal(_popup);
    final pick = NativeCallable<Plain>.isolateLocal(
      (Ref _, Ref at) => _port.send(_open[at.address].id),
    );
    final show = NativeCallable<Idle>.isolateLocal((Ref text) {
      _apply(_gtk.take(text.cast()));
      return 0;
    }, exceptionalReturn: 0);
    final quit = NativeCallable<Idle>.isolateLocal((Ref _) {
      _gtk
        ..setVisible(_icon, 0)
        ..mainQuit();
      return 0;
    }, exceptionalReturn: 0);
    _pick = pick.nativeFunction.cast();
    _gtk
      ..connect(_icon, 'activate', click.nativeFunction.cast())
      ..connect(_icon, 'popup-menu', popup.nativeFunction.cast());
    _port.send((show.nativeFunction.address, quit.nativeFunction.address));
    _gtk.main();
    for (final callback in [click, popup, pick, show, quit]) {
      callback.close();
    }
  }

  late final Ref _pick;

  void _apply(String json) {
    _look = TrayLook.fromJson(jsonDecode(json) as Map<String, Object?>);
    _gtk
      ..withText(_look.icon, (text) => _gtk.setIcon(_icon, text))
      ..withText(_look.tooltip, (text) => _gtk.setTooltip(_icon, text));
  }

  void _popup(Ref icon, int button, int time, Ref _) {
    if (_menu != nullptr) _gtk.destroy(_menu);
    final menu = _menu = _gtk.newMenu();
    for (final (at, item) in (_open = _look.menu).indexed) {
      final line = _gtk.withText(item.label, _gtk.newItem);
      _gtk
        ..connect(line, 'activate', _pick, .fromAddress(at))
        ..append(menu, line);
    }
    _gtk
      ..showAll(menu)
      ..popup(menu, nullptr, nullptr, nullptr, icon, button, time);
  }
}
