import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app_recorder/app_recorder.dart';
import 'package:app_recorder/src/recorder.dart';
import 'package:app_recorder/src/scene.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

late Directory dir;
Object? broken;
var display = 0;
var image = 0;
var taken = 0;
void Function()? onPicture;

void allow([Map<String, Object?> rules = const {}]) =>
    File('${dir.path}/on').writeAsStringSync(jsonEncode(rules));

List<Map<String, dynamic>> lines([String? kind]) => [
  if (Directory('${dir.path}/log').existsSync())
    for (final f in Directory('${dir.path}/log').listSync().cast<File>())
      for (final l in f.readAsLinesSync())
        if (jsonDecode(l) case final Map<String, dynamic> m
            when kind == null || m['kind'] == kind)
          m,
];
int shots() => Directory('${dir.path}/shots').listSync().length;

Widget page(Widget body, {String title = 'Shopping'}) => MaterialApp(
  home: Scaffold(
    appBar: AppBar(title: Text(title)),
    body: body,
  ),
);

/// Every test has one recorder: nothing takes its hooks out of Flutter again.
Future<void> start(WidgetTester tester, Widget app) async {
  await tester.pumpWidget(app);
  final recorder = Recorder(
    where: () async {
      if (broken case final Object b) throw b;
      return {'dir': dir.path, 'app': 'com.kuhy.test', 'display': display};
    },
    picture: () async {
      taken++;
      onPicture?.call();
      return Uint8List.fromList([image++]);
    },
  )..attach();
  addTearDown(recorder.detach);
  await tester.pump();
  await tester.pump();
}

void state(WidgetTester tester, AppLifecycleState s) =>
    tester.binding.handleAppLifecycleStateChanged(s);
void away(WidgetTester tester) {
  state(tester, AppLifecycleState.inactive);
  state(tester, AppLifecycleState.hidden);
}

/// A folder of its own for each test.
void fresh() {
  setUp(() {
    dir = Directory.systemTemp.createTempSync('recorder');
    broken = null;
    display = image = taken = 0;
    onPicture = null;
  });
  tearDown(() => dir.deleteSync(recursive: true));
}
