import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_location/platform_location.dart';

/// Only what every fake had before there was a compass.
class OldFake extends PlatformLocation {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Held flat, its top towards [heading].
  List<double> flat(double heading) => rotationOf(-heading, 0, 0);

  Matcher degrees(double value) => closeTo(value, 0.001);

  test('flat on a table it points where its top does', () {
    for (final heading in [0.0, 45.0, 90.0, 180.0, 270.0, 359.0]) {
      expect(headingOf(flat(heading)), degrees(heading));
    }
  });

  test('tilted, upright and beyond it points where its back does', () {
    for (final tilt in [10.0, 45.0, 80.0, 90.0, 100.0, 130.0]) {
      expect(headingOf(rotationOf(-30, tilt, 0)), degrees(30), reason: '$tilt');
    }
  });

  test('a phone on its side points where the top of its screen does', () {
    expect(headingOf(flat(0), turns: 1), degrees(90));
    expect(headingOf(flat(0), turns: 2), degrees(180));
    expect(headingOf(flat(0), turns: 3), degrees(270));
  });

  test('true north is beside magnetic north', () {
    expect(headingOf(flat(10), declination: 6.5), degrees(16.5));
    expect(headingOf(flat(358), declination: 6.5), degrees(4.5));
    expect(headingOf(flat(2), declination: -6.5), degrees(355.5));
  });

  test('compass decodes what the sensor says', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockStreamHandler(
            kPlatformLocationCompass,
            MockStreamHandler.inline(
              onListen: (_, sink) => sink
                ..success({
                  'matrix': Float32List.fromList(flat(90)),
                  'turns': 0,
                  'declination': 5.0,
                })
                ..success({
                  'matrix': Float32List.fromList(flat(90)),
                  'turns': 3,
                  'declination': 0.0,
                })
                ..endOfStream(),
            ),
          );
    addTearDown(
      () => messenger.setMockStreamHandler(kPlatformLocationCompass, null),
    );
    expect(await MethodChannelPlatformLocation().compass().toList(), [
      closeTo(95, 0.01),
      closeTo(0, 0.01),
    ]);
  });

  test('a fake from before the compass has none', () async {
    expect(await OldFake().compass().toList(), isEmpty);
  });
}
