/// LibreWolf blocks WebGL on each site until kuhy allows it, and shows only a
/// small icon in the address bar. Flutter then draws on the CPU, and a frame
/// of the todoImplementer board took 2 s on his 4K screen (2026-12-30), for
/// two reasons this file takes away. The theme takes away a third: the CPU
/// needs 0.5 s for the see-through dark layer that a dialog puts over the
/// whole page.
///
/// 1. Its fingerprint protection says that each pixel is four
///    (`devicePixelRatio` 2), so the app draws four times too much.
/// 2. Flutter gives each `Opacity` and `FadeTransition` a layer as big as the
///    whole page, however small the thing that fades.
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math';

import 'package:flutter/foundation.dart';

bool? _onCpu;

/// The theme builders call this, so each app has it before its first frame.
/// Says whether Flutter draws on the CPU here.
bool drawSmoothly() => _onCpu ??= _start();

bool _start() {
  if (globalContext.has('mozInnerScreenX')) drawRealPixels();
  final kit = globalContext['flutterCanvasKit'] as JSObject?;
  if (kit == null || _hasWebGL()) return false;
  shrinkFades(kit);
  return true;
}

bool _hasWebGL() => ['webgl2', 'webgl'].any((kind) {
  final context = _createElement('canvas').getContext(kind);
  context
      ?.callMethod<JSObject?>('getExtension'.toJS, 'WEBGL_lose_context'.toJS)
      ?.callMethod('loseContext'.toJS);
  return context != null;
});

/// The size of a box in real pixels tells the true ratio. Only a Firefox that
/// hides the ratio says another one, so elsewhere nothing changes. (Chromium
/// says another one when a test or its DevTools sets the ratio.)
@visibleForTesting
void drawRealPixels() {
  const side = 300; // whole pixels at each usual zoom
  final box = _createElement('div')
    ..setAttribute(
      'style',
      'position:fixed;top:0;left:0;width:${side}px;height:1px;'
          'visibility:hidden;pointer-events:none',
    );
  double? real;
  void look(JSArray<_Entry> entries, JSObject _) {
    final sizes = entries.toDart.last.devicePixelContentBoxSize;
    if (sizes == null) return;
    final ratio = sizes.toDart.first.inlineSize / side;
    if (ratio == 0 || (ratio - _devicePixelRatio).abs() < 0.02) return;
    if (real == null) {
      _defineProperty(
        globalContext,
        'devicePixelRatio',
        JSObject()
          ..['configurable'] = true.toJS
          ..['get'] = (() => real!.toJS).toJS,
      );
    }
    real = ratio;
    // Flutter reads the ratio again. It listens here, not on the window: told
    // there, it kept its old size and drew the page twice too big.
    (_visualViewport ?? globalContext).callMethod<JSAny?>(
      'dispatchEvent'.toJS,
      _Event('resize'),
    );
  }

  _append(box);
  try {
    _ResizeObserver(
      look.toJS,
    ).observe(box, JSObject()..['box'] = 'device-pixel-content-box'.toJS);
  } on Object {
    box.remove(); // Safari does not know this box
  }
}

/// Flutter asks for a layer of the whole page (`Rect.largest`) before it draws
/// what fades. The calls after that wait until the fade ends: by then the size
/// of its pictures is known, and the layer gets that size.
@visibleForTesting
void shrinkFades(JSObject kit) {
  final drawing = (kit['Canvas']! as JSObject)['prototype']! as JSObject;
  final waiting = _create(drawing);
  final fades = Expando<_Fade>();
  for (final name in _getOwnPropertyNames(drawing).toDart) {
    final real = drawing[name.toDart];
    if (name.toDart == 'constructor' || !real.typeofEquals('function')) {
      continue;
    }
    waiting[name.toDart] = _wrap(
      real! as JSFunction,
      (real, canvas, args) => fades[canvas]!.take(name.toDart, real, args),
    );
  }
  drawing['saveLayer'] = _wrap(drawing['saveLayer']! as JSFunction, (
    real,
    canvas,
    args,
  ) {
    final [_, bounds, backdrop, ...] = args.toDart;
    if (bounds == null || backdrop != null) return _call(real, canvas, args);
    final [left, _, right, _] = (bounds as JSFloat32Array).toDart;
    if (right - left < _Fade.whole) return _call(real, canvas, args);
    final fade = fades[canvas] = _Fade(kit, drawing, canvas)..wait(real, args);
    _setPrototypeOf(canvas, waiting);
    return fade.depth.toJS;
  });
}

typedef _Take =
    JSAny? Function(JSFunction real, JSObject canvas, JSArray<JSAny?> args);

JSObject _wrap(JSFunction real, _Take take) =>
    _Proxy(real, JSObject()..['apply'] = take.toJS);

/// One fade on one canvas, and the calls that wait for its size.
class _Fade {
  _Fade(this.kit, this.drawing, this.canvas)
    : depth = canvas.callMethod<JSNumber>('getSaveCount'.toJS).toDartInt;

  /// `Rect.largest` is 2e9 wide.
  static const whole = 1e8;

  final JSObject kit;
  final JSObject drawing;
  final JSObject canvas;
  final int depth;
  final _calls = <(JSFunction, List<JSAny?>)>[];
  final _copies = <JSObject>[];

  /// Each open `save` with its transform: x = a·x + b·y + c, y = d·x + e·y + f.
  final _at = <List<double>>[
    [1, 0, 0, 0, 1, 0],
  ];
  Rectangle<double>? _box;

  JSAny? take(String name, JSFunction real, JSArray<JSAny?> args) {
    if (name == 'restore' && _at.length == 1) {
      wait(real, args);
      final box = _box;
      _draw(
        box == null
            ? [0, 0, 0, 0]
            : [box.left - 1, box.top - 1, box.right + 1, box.bottom + 1],
      );
      return null;
    }
    if (!_follow(name, args.toDart)) {
      _draw(null);
      return _call(real, canvas, args);
    }
    wait(real, args);
    return name.startsWith('save') ? (depth + _at.length - 1).toJS : null;
  }

  /// Flutter deletes a paint or a path right after the call, so keep a copy.
  void wait(JSFunction real, JSArray<JSAny?> args) => _calls.add((
    real,
    [
      for (final arg in args.toDart)
        if (arg.instanceof(kit['Paint']! as JSFunction) ||
            arg.instanceof(kit['Path']! as JSFunction))
          _copy(arg! as JSObject)
        else
          arg,
    ],
  ));

  JSObject _copy(JSObject arg) {
    final copy = arg.callMethod<JSObject>('copy'.toJS);
    _copies.add(copy);
    return copy;
  }

  /// Makes the calls. Without a [box] the layer stays as big as the page.
  void _draw(List<double>? box) {
    _setPrototypeOf(canvas, drawing);
    if (box != null) _calls.first.$2[1] = Float32List.fromList(box).toJS;
    for (final (real, args) in _calls) {
      _call(real, canvas, args.toJS);
    }
    for (final copy in _copies) {
      copy.callMethod<JSAny?>('delete'.toJS);
    }
  }

  /// False for a call whose size is not known.
  bool _follow(String name, List<JSAny?> args) {
    switch (name) {
      case 'save':
        _at.add(_at.last);
      case 'saveLayer' when args[2] == null:
        _at.add(_at.last);
      case 'restore':
        _at.removeLast();
      case 'translate':
        _move([
          1, 0, (args[0]! as JSNumber).toDartDouble, //
          0, 1, (args[1]! as JSNumber).toDartDouble,
        ]);
      case 'concat':
        final m = (args[0]! as JSFloat32Array).toDart;
        if (m.length != 16 || m[12] != 0 || m[13] != 0 || m[15] != 1) {
          return false; // it has depth
        }
        _move([m[0], m[1], m[3], m[4], m[5], m[7]]);
      case 'clipRect' || 'clipRRect' || 'clipPath':
        break; // it can only make the box smaller
      case 'drawPicture':
        final picture = args[0]! as JSObject;
        return _add(picture.callMethod<JSFloat32Array>('cullRect'.toJS).toDart);
      default:
        return false;
    }
    return true;
  }

  void _move(List<double> n) {
    final m = _at.last;
    _at.last = [
      for (final r in [0, 3]) ...[
        m[r] * n[0] + m[r + 1] * n[3],
        m[r] * n[1] + m[r + 1] * n[4],
        m[r] * n[2] + m[r + 1] * n[5] + m[r + 2],
      ],
    ];
  }

  bool _add(List<double> picture) {
    final [left, top, right, bottom] = picture;
    if (left >= right || top >= bottom) return true;
    if (right - left > whole || bottom - top > whole) return false;
    final m = _at.last;
    for (final (x, y) in [
      (left, top),
      (right, top),
      (left, bottom),
      (right, bottom),
    ]) {
      final corner = Rectangle<double>(
        m[0] * x + m[1] * y + m[2],
        m[3] * x + m[4] * y + m[5],
        0,
        0,
      );
      _box = _box?.boundingBox(corner) ?? corner;
    }
    return true;
  }
}

@JS('document.createElement')
external _Element _createElement(String tag);

@JS('document.documentElement.append')
external void _append(JSObject child);

@JS('devicePixelRatio')
external double get _devicePixelRatio;

@JS('visualViewport')
external JSObject? get _visualViewport;

@JS('Object.create')
external JSObject _create(JSObject prototype);

@JS('Object.defineProperty')
external void _defineProperty(JSObject on, String name, JSObject how);

@JS('Object.getOwnPropertyNames')
external JSArray<JSString> _getOwnPropertyNames(JSObject of);

@JS('Object.setPrototypeOf')
external void _setPrototypeOf(JSObject of, JSObject prototype);

@JS('Reflect.apply')
external JSAny? _call(JSFunction real, JSObject on, JSArray<JSAny?> args);

@JS('Proxy')
extension type _Proxy._(JSObject _) implements JSObject {
  external _Proxy(JSFunction target, JSObject traps);
}

@JS('Event')
extension type _Event._(JSObject _) implements JSObject {
  external _Event(String type);
}

@JS('Element')
extension type _Element._(JSObject _) implements JSObject {
  external JSObject? getContext(String kind);
  external void setAttribute(String name, String value);
  external void remove();
}

@JS('ResizeObserver')
extension type _ResizeObserver._(JSObject _) implements JSObject {
  external _ResizeObserver(JSFunction look);
  external void observe(JSObject target, JSObject options);
}

extension type _Entry._(JSObject _) implements JSObject {
  external JSArray<_Size>? get devicePixelContentBoxSize;
}

extension type _Size._(JSObject _) implements JSObject {
  external double get inlineSize;
}
