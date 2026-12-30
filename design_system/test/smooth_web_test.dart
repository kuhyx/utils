@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:design_system/src/smooth_web_browser.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

ui.Picture _square(Color color, Rect rect) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(rect, Paint()..color = color);
  return recorder.endRecording();
}

/// Fades in all shapes: moved, turned, cut, one in another, and an empty one.
Future<List<int>> _draw() async {
  final red = _square(
    const Color(0xffff0000),
    const Rect.fromLTWH(5, 5, 40, 20),
  );
  final blue = _square(
    const Color(0xff0000ff),
    const Rect.fromLTWH(20, 0, 30, 50),
  );
  final builder = ui.SceneBuilder()
    ..addPicture(Offset.zero, blue)
    ..pushOpacity(100, offset: const Offset(30, 30))
    ..addPicture(const Offset(3, 4), red)
    ..pushTransform((Matrix4.rotationZ(0.5)..scaleByDouble(2, 2, 1, 1)).storage)
    ..addPicture(Offset.zero, blue)
    ..pop()
    ..pushClipRect(const Rect.fromLTWH(0, 0, 60, 60))
    ..pushOpacity(128, offset: const Offset(20, 20))
    ..addPicture(Offset.zero, red)
    ..pop()
    ..pop()
    ..pop()
    ..pushOpacity(50)
    ..pop()
    ..addPicture(const Offset(100, 100), red);
  final image = await builder.build().toImage(200, 200);
  return (await image.toByteData())!.buffer.asUint8List();
}

void main() {
  testWidgets('a fade in a layer of its own size looks the same', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final before = await _draw();
      final kit = globalContext['flutterCanvasKit']! as JSObject;
      final drawing = (kit['Canvas']! as JSObject)['prototype']! as JSObject;
      final real = drawing['saveLayer']! as JSFunction;
      final sizes = <double>[];
      drawing['saveLayer'] =
          ((
                JSObject canvas,
                JSAny? paint,
                JSFloat32Array? box,
                JSAny? backdrop,
                JSAny? flags,
                JSAny? mode,
              ) {
                final [left, _, right, _] = box!.toDart;
                sizes.add(right - left);
                return real.callMethodVarArgs<JSAny?>('call'.toJS, [
                  canvas, paint, box, backdrop, flags, mode, //
                ]);
              })
              .toJSCaptureThis;
      shrinkFades(kit);
      expect(await _draw(), before);
      // The fade inside another one lies in the layer of that one.
      expect(sizes.where((size) => size < 200), hasLength(1));
      expect(before.toSet().length, greaterThan(4));
    });
  });

  // LibreWolf says 2 where the screen has 1.
  test('Flutter hears of the true ratio', () async {
    final window = globalContext;
    final object = window['Object']! as JSObject;
    final before = window['devicePixelRatio'];
    // Not a plain assignment: drawRealPixels leaves a getter there.
    void say(JSAny? ratio) => object.callMethod<JSAny?>(
      'defineProperty'.toJS,
      window,
      'devicePixelRatio'.toJS,
      JSObject()
        ..['configurable'] = true.toJS
        ..['value'] = ratio,
    );
    say(2.toJS);
    addTearDown(() => say(before));
    final heard = Completer<double>();
    // Flutter listens on the visual viewport, and not on the window.
    (window['visualViewport']! as JSObject).callMethod<JSAny?>(
      'addEventListener'.toJS,
      'resize'.toJS,
      (JSObject _) {
        final ratio = window['devicePixelRatio']! as JSNumber;
        if (!heard.isCompleted) heard.complete(ratio.toDartDouble);
      }.toJS,
    );
    drawRealPixels();
    expect(await heard.future, before.dartify());
  });

  // LibreWolf answers each look into a canvas with noise, so CanvasKit has to
  // decode there. Chromium's decoder needs createImageBitmap.
  test('only Firefox decodes pictures without createImageBitmap', () async {
    final kit = globalContext['flutterCanvasKit']! as JSObject;
    final before = globalContext['createImageBitmap'];
    addTearDown(() {
      globalContext['createImageBitmap'] = before;
      globalContext.delete('mozInnerScreenX'.toJS);
    });
    easePictures(kit);
    final png = await _square(
      const Color(0xff123456),
      const Rect.fromLTWH(0, 0, 8, 8),
    ).toImageSync(8, 8).toByteData(format: ui.ImageByteFormat.png);
    final codec = await ui.instantiateImageCodec(png!.buffer.asUint8List());
    final pixels = await (await codec.getNextFrame()).image.toByteData();
    expect(pixels!.buffer.asUint8List().take(4), [0x12, 0x34, 0x56, 0xff]);

    globalContext['mozInnerScreenX'] = 0.toJS;
    easePictures(kit);
    expect(globalContext.has('createImageBitmap'), isFalse);
  });

  test('CanvasKit hears which picture has no holes', () {
    final kit = JSObject()
      ..['AlphaType'] = {'Premul': 'premul', 'Opaque': 'opaque'}.jsify()
      ..['ColorType'] = {'RGBA_8888': 'rgba', 'BGRA_8888': 'bgra'}.jsify()
      ..['Canvas'] = (JSObject()..['prototype'] = JSObject());
    final made = <Object?>[];
    kit['MakeImage'] = ((JSObject info, JSAny? bytes, JSAny? row) {
      made.add((info['alphaType'].dartify(), info['width'].dartify()));
    }).toJS;
    (kit['Canvas']! as JSObject).getProperty<JSObject>(
      'prototype'.toJS,
    )['drawImageRectOptions'] = (() {}).toJS;
    easePictures(kit);
    for (final (type, last) in [('rgba', 255), ('rgba', 254), ('f16', 255)]) {
      kit.callMethod<JSAny?>(
        'MakeImage'.toJS,
        {'alphaType': 'premul', 'colorType': type, 'width': 2}.jsify(),
        Uint8List.fromList([1, 2, 3, 255, 4, 5, 6, last]).toJS,
        8.toJS,
      );
    }
    expect(made, [('opaque', 2), ('premul', 2), ('premul', 2)]);
  });

  test('a picture shrinks in steps only where that shows', () {
    final drawing = JSObject();
    final kit = JSObject()
      ..['MipmapMode'] = {'None': 'none', 'Linear': 'linear'}.jsify()
      ..['MakeImage'] = (() {}).toJS
      ..['Canvas'] = (JSObject()..['prototype'] = drawing);
    final steps = <Object?>[];
    drawing['drawImageRectOptions'] =
        ((JSAny? image, JSAny? from, JSAny? to, JSAny? filter, JSAny? mips) {
          steps.add(mips.dartify());
        }).toJS;
    easePictures(kit);
    JSAny box(double width, double height) =>
        Float32List.fromList([5, 5, 5 + width, 5 + height]).toJS;
    for (final to in [box(256, 256), box(600, 600), box(256, 200)]) {
      drawing.callMethodVarArgs<JSAny?>('drawImageRectOptions'.toJS, [
        null, box(512, 512), to, 'linear'.toJS, 'linear'.toJS, null, //
      ]);
    }
    expect(steps, ['none', 'none', 'linear']);
  });
}
