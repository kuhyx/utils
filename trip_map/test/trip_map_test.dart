import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trip_map/trip_map.dart';

const _home = TripEnd(position: LatLng(52.23, 20.98));
const _stop = TripEnd(position: LatLng(52.22, 20.99));
const _work = TripEnd(position: LatLng(52.17, 21.05));

TripRoute _route(TripEnd from, TripEnd to, [List<TripLeg> legs = const []]) =>
    TripRoute(
      from: from,
      to: to,
      mode: TripMode.transit,
      start: DateTime.utc(2026, 12, 26, 12),
      end: DateTime.utc(2026, 12, 26, 13),
      legs: legs,
    );

final TripRoute _trip = _route(_home, _work, [
  TripLeg(points: [_home.position, _stop.position], onFoot: true),
  TripLeg(
    points: [_stop.position, const LatLng(52.15, 21.1), _work.position],
    color: 0xffffee00,
    label: '175',
  ),
  const TripLeg(points: [], label: 'nowhere'),
]);

Future<void> _show(
  WidgetTester tester,
  List<TripRoute> routes, {
  Brightness brightness = Brightness.light,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: Align(
        child: TripMap(routes, userAgentPackageName: 'com.kuhy.test'),
      ),
    ),
  );
  // The map knows its size, and so what fits on it, a frame later.
  await tester.pumpAndSettle();
}

void main() {
  // The cache of the tiles asks for a folder.
  final folder = Directory.systemTemp.createTempSync('trip_map');
  tearDownAll(() => folder.deleteSync(recursive: true));
  setUp(
    () => TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => folder.path,
        ),
  );

  List<Polyline> lines(WidgetTester tester) =>
      tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines;
  MapCamera camera(WidgetTester tester) =>
      MapCamera.of(tester.element(find.byType(PolylineLayer)));

  testWidgets('the whole trip is on the map', (tester) async {
    await _show(tester, [_trip]);
    final [walk, ride] = lines(tester);
    expect((walk.color, walk.strokeWidth), (const Color(0xff4285f4), 5));
    expect(walk.pattern, const StrokePattern.dotted());
    expect((ride.color, ride.strokeWidth), (const Color(0xffffee00), 7));
    expect(ride.pattern, const StrokePattern.solid());
    expect(find.text(' 175 '), findsOneWidget);
    // Dark on yellow.
    expect(tester.widget<Text>(find.text(' 175 ')).style!.color, Colors.black);
    expect(find.byIcon(Icons.trip_origin), findsOneWidget);
    expect(find.byIcon(Icons.place), findsOneWidget);
    expect(find.text('© OpenStreetMap'), findsOneWidget);
    expect(tester.getSize(find.byType(TripMap)).height, 220);
    final seen = camera(tester).visibleBounds;
    for (final leg in _trip.legs) {
      expect(leg.points.every(seen.contains), isTrue);
    }
    expect(camera(tester).zoom, greaterThan(9));
  });

  testWidgets('stages in a row are one map', (tester) async {
    await _show(tester, [_route(_home, _stop), _route(_stop, _work)]);
    expect(find.byIcon(Icons.trip_origin), findsNWidgets(2));
    expect(find.byIcon(Icons.place), findsOneWidget);
    final before = camera(tester).center;
    // Another trip moves the map.
    await _show(tester, [_route(_stop, _work)]);
    expect(camera(tester).center, isNot(before));
  });

  testWidgets('a trip to the same spot does not zoom without end', (
    tester,
  ) async {
    await _show(tester, [_route(_home, _home)]);
    expect(camera(tester).zoom, 16);
  });

  testWidgets('a vehicle without a colour, on a dark map', (tester) async {
    TileLayer tiles() => tester.widget(find.byType(TileLayer));
    final trip = _route(_home, _work, [
      TripLeg(points: [_home.position, _work.position], label: 'R1'),
    ]);
    await _show(tester, [trip]);
    expect(tiles().tileBuilder, isNull);
    // No ink holds 7:1 on the usual blue: it is the edge of a white sign.
    final sign = tester
        .widgetList<ColoredBox>(
          find.ancestor(
            of: find.text(' R1 '),
            matching: find.byType(ColoredBox),
          ),
        )
        .take(2);
    expect(
      [for (final box in sign) box.color],
      [Colors.white, const Color(0xff4285f4)],
    );
    expect(tester.widget<Text>(find.text(' R1 ')).style!.color, Colors.black);
    await _show(tester, [trip], brightness: Brightness.dark);
    expect(tiles().tileBuilder, isNotNull);
  });

  testWidgets('a dark line has white ink, and a sign grows with the text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _show(tester, [
      _route(_home, _work, [
        TripLeg(
          points: [_home.position, _work.position],
          color: 0xff003366,
          label: 'M1',
        ),
      ]),
    ]);
    expect(tester.widget<Text>(find.text(' M1 ')).style!.color, Colors.white);
    final layer = tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    expect((layer.markers.last.width, layer.markers.last.height), (144, 48));
  });

  testWidgets('no trips, no map', (tester) async {
    await _show(tester, []);
    expect(find.byType(FlutterMap), findsNothing);
  });
}
