/// Turns what happens in the app into log lines and pictures.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:app_recorder/src/scene.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// One finger on the glass.
typedef _Finger = ({Offset at, Duration since, Hit hit, String title});

/// Writes to `log/<ten minutes>.jsonl` and `shots/<ms>.webp` in the folder that
/// [where] names, and only while the PC's switch, the file `on`, lies there.
class Recorder {
  /// The two callbacks are the Android half.
  Recorder({required this.where, required this.picture});

  /// The app's folder, its package and the display it is on; null for none.
  final Future<Map<String, Object?>?> Function() where;

  /// The app's own surface as a WebP file; null when there is none just now.
  final Future<Uint8List?> Function() picture;

  /// How often a screen that changed gets a picture.
  static const every = Duration(seconds: 2);

  /// The PC starts a new span at a gap, so a quiet app says it is there.
  static const alive = Duration(minutes: 1);

  /// How long he pauses before what he typed counts as one text.
  static const pause = Duration(seconds: 3);

  /// What a tap changed on the screen is there after this.
  static const settle = Duration(milliseconds: 300);

  /// About six hours of pictures, for a phone the PC does not reach.
  static const mostPictures = 10000;

  AppLifecycleListener? _life;
  Directory? _dir;
  String _app = '';
  RegExp? _secret;
  bool _timeOnly = false;
  bool _front = false;
  bool _dirty = true;
  bool _busy = false;
  int _pictures = 0;
  Uint8List? _last;
  Duration _quiet = Duration.zero;
  String? _title;
  bool _hidden = true;
  Timer? _tick;
  Timer? _settled;
  Timer? _typing;
  EditableTextState? _field;
  TextEditingController? _typed;
  String _before = '';
  final Map<int, _Finger> _fingers = {};

  bool get _on => _dir != null && _front;

  /// Hooks into Flutter. Only its lifecycle costs anything while it is off.
  void attach() {
    final binding = WidgetsBinding.instance;
    _life = AppLifecycleListener(onStateChange: _state);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_touched);
    SchedulerBinding.instance.addPersistentFrameCallback((_) => _dirty = true);
    FocusManager.instance.addListener(_focused);
    if (binding.lifecycleState case null || AppLifecycleState.resumed) {
      unawaited(_enter());
    }
  }

  /// Lets go of Flutter again, for the next test.
  @visibleForTesting
  void detach() {
    _stop();
    _life?.dispose();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_touched);
    FocusManager.instance.removeListener(_focused);
  }

  void _touched(PointerEvent event) => _guard(() => _pointer(event));
  void _focused() => _guard(_focus);

  /// A fault in here must never reach the app: it ends the recording, and the
  /// PC reads why.
  void _guard(void Function() job) {
    if (!_on) return;
    try {
      job();
      // An Error counts, too: Flutter throws them.
      // ignore: avoid_catches_without_on_clauses
    } catch (e) {
      _broke(e);
    }
  }

  void _broke(Object error) {
    final dir = _dir;
    _stop();
    _dir = null;
    if (dir == null) return;
    try {
      _write(dir, 'broken', {'error': '${error.runtimeType}: $error'});
    } on FileSystemException {
      // The disk is full, most likely: then there is no way to tell.
    }
  }

  void _state(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_enter());
    } else if (state != AppLifecycleState.inactive) {
      _guard(() {
        _flush();
        _log('leave');
      });
      _stop();
    }
  }

  Future<void> _enter() async {
    if (_front) return;
    _front = true;
    try {
      final at = await where();
      if (!_front) return;
      _dir = null;
      final dir = at?['dir'];
      if (at == null || dir is! String) return;
      final on = File('$dir/on');
      if (!on.existsSync()) return;
      final rules = jsonDecode(on.readAsStringSync()) as Map<String, Object?>;
      // Claude tries his apps on displays that nobody sees.
      if (at['display'] != 0 && rules['displays'] != 'all') return;
      final secret = rules['secret'];
      _secret = secret is String ? RegExp(secret, caseSensitive: false) : null;
      _timeOnly = rules['only'] == 'time';
      _app = '${at['app']}';
      _begin(Directory(dir));
      // An Error counts, too: Flutter throws them.
      // ignore: avoid_catches_without_on_clauses
    } catch (e) {
      _broke(e);
    }
  }

  void _begin(Directory dir) {
    for (final name in ['log', 'shots']) {
      Directory('${dir.path}/$name').createSync(recursive: true);
    }
    _pictures = Directory('${dir.path}/shots').listSync().length;
    _dir = dir;
    _title = null;
    _dirty = true;
    _log('start');
    _look();
    _focus();
    _tick = Timer.periodic(every, (_) => _guard(_beat));
    unawaited(_shoot());
  }

  void _stop() {
    _front = false;
    _tick?.cancel();
    _settled?.cancel();
    _typing?.cancel();
    _typed?.removeListener(_keys);
    _typed = null;
    _field = null;
    _fingers.clear();
  }

  void _beat() {
    _look();
    if ((_quiet += every) >= alive) _log('alive');
    unawaited(_shoot());
  }

  void _write(Directory dir, String kind, Map<String, Object?> data) {
    final ms = DateTime.now().millisecondsSinceEpoch;
    final line = jsonEncode({
      ...data,
      't': ms / 1000,
      'kind': kind,
      'app': _app,
    });
    File(
      '${dir.path}/log/${ms ~/ 600000 * 600}.jsonl',
    ).writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
  }

  void _log(String kind, [Map<String, Object?> data = const {}]) {
    _write(_dir!, kind, data);
    _quiet = Duration.zero;
  }

  /// Is the screen private, and which one is it? The log gets a new name.
  Scene _look() {
    final seen = look();
    final secret =
        _timeOnly || seen.secret || (_secret?.hasMatch(seen.name) ?? false);
    final title = secret ? '' : seen.name;
    if (title != _title) {
      _flush();
      _title = title;
      _log('window', {'title': title});
    }
    _hidden = secret;
    return (name: title, secret: secret, film: seen.film);
  }

  Future<void> _shoot() async {
    if (_busy || !_dirty || _pictures >= mostPictures) return;
    _busy = true;
    try {
      bool dark() {
        final seen = _look();
        return seen.secret || seen.film;
      }

      if (!_on || dark()) return;
      _dirty = false;
      final at = DateTime.now();
      final image = await picture();
      // A password field may have opened while the picture was taken.
      if (image == null || !_on || dark() || listEquals(image, _last)) return;
      _last = image;
      final shots = '${_dir!.path}/shots';
      File('$shots/tmp')
        ..writeAsBytesSync(image)
        ..renameSync('$shots/${at.millisecondsSinceEpoch}.webp');
      _pictures++;
      // An Error counts, too: Flutter throws them.
      // ignore: avoid_catches_without_on_clauses
    } catch (e) {
      _broke(e);
    } finally {
      _busy = false;
    }
  }

  void _pointer(PointerEvent event) {
    if (event is PointerDownEvent) {
      final seen = _look();
      if (seen.secret) return;
      _fingers[event.pointer] = (
        at: event.position,
        since: event.timeStamp,
        hit: hit(event.position, event.viewId),
        title: seen.name,
      );
      // The screen as he saw it when he tapped.
      unawaited(_shoot());
    } else if (event is PointerUpEvent) {
      final finger = _fingers.remove(event.pointer);
      if (finger != null) _lifted(finger, event);
      _settled?.cancel();
      _settled = Timer(settle, () => _guard(_look));
    } else if (event is PointerCancelEvent) {
      _fingers.remove(event.pointer);
    }
  }

  void _lifted(_Finger finger, PointerUpEvent event) {
    final x = finger.at.dx.round();
    final y = finger.at.dy.round();
    if ((event.position - finger.at).distance > kTouchSlop) {
      final to = {
        'x': event.position.dx.round(),
        'y': event.position.dy.round(),
      };
      _log('touch', {'x': x, 'y': y, 'to': to});
      return;
    }
    final size = WidgetsBinding.instance.renderViews
        .firstWhere((v) => v.flutterView.viewId == event.viewId)
        .size;
    final long = event.timeStamp - finger.since >= kLongPressTimeout;
    _log('ui', {
      'what': long ? 'held' : 'tapped',
      'label': finger.hit.label,
      'view': '',
      'page': finger.title,
      'x': x,
      'y': y,
      'w': size.width.round(),
      'h': size.height.round(),
      if (finger.hit.dead) 'dead': true,
    });
  }

  void _focus() {
    final state = FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>();
    if (identical(state, _field)) return;
    _flush();
    _typed?.removeListener(_keys);
    _field = state;
    _typed = state?.widget.controller;
    _before = _typed?.text ?? '';
    _typed?.addListener(_keys);
  }

  void _keys() {
    // It also rings when only the cursor moves.
    if (_typed?.text == _before) return;
    _typing?.cancel();
    _typing = Timer(pause, () => _guard(_flush));
  }

  void _flush() {
    _typing?.cancel();
    final field = _field;
    final text = _typed?.text ?? '';
    if (field == null || text == _before) return;
    _before = text;
    if (_hidden || hides(field.widget)) return;
    final name = field.mounted ? fieldName(field.context as Element) : '';
    _log('text', {
      'view': name,
      'text': text.substring(0, min(text.length, 2000)),
    });
  }
}
