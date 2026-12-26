import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:trip_map/trip_map.dart';

const _home = TripEnd(
  position: LatLng(52.22971, 20.98421),
  name: 'Żółta 5 & co',
  zone: 'Europe/Warsaw',
);
const _work = TripEnd(position: LatLng(52.17, 21.05), name: 'Work');
final _start = DateTime.utc(2026, 12, 26, 12);
final _end = DateTime.utc(2026, 12, 26, 12, 40);

TripRoute _route({
  TripMode mode = TripMode.transit,
  TripEnd from = _home,
  List<TripLeg>? legs,
}) => TripRoute(
  from: from,
  to: _work,
  mode: mode,
  start: _start,
  end: _end,
  legs:
      legs ??
      const [
        TripLeg(
          points: [LatLng(52.22971, 20.98421), LatLng(52.22, 20.99)],
          onFoot: true,
        ),
        TripLeg(
          points: [LatLng(52.22, 20.99), LatLng(-10, 40.5), _south],
          color: 0xff8b0000,
          label: '1~2',
        ),
      ],
);
const _south = LatLng(-52.17, -21.05);

void main() {
  test('a trip comes back from its link', () {
    final link = _route().link;
    expect(link.scheme, 'osmtransit');
    expect(link.host, 'trip');
    expect('$link', matches(RegExp(r'^[!-~]+$')));
    final back = TripRoute.read('$link')!;
    expect(back.from.name, _home.name);
    expect(back.from.zone, 'Europe/Warsaw');
    expect(back.from.position, _home.position);
    expect(back.to.zone, isNull);
    expect(back.mode, TripMode.transit);
    expect((back.start, back.end), (_start, _end));
    final [walk, ride] = back.legs;
    expect((walk.onFoot, walk.color, walk.label), (true, null, ''));
    expect((ride.onFoot, ride.color, ride.label), (false, 0xff8b0000, '1~2'));
    expect(ride.points, _route().legs.last.points);
    expect(back.link, link);
  });

  test('what is no trip is not read', () {
    final link = '${_route().link}';
    for (final text in [
      '',
      'https://www.openstreetmap.org/',
      '::not a link',
      'osmtransit://other',
      'osmtransit://trip',
      'osmtransit://trip?from=%FF',
      link.replaceFirst('mode=transit', 'mode=rocket'),
      link.replaceFirst('start=2026', 'start=soon'),
      link.replaceFirst('from=52', 'from=952'),
      link.replaceFirst('from=52', 'from=NaN'),
      link.replaceFirst('from=', 'from=1%2C'),
      link.replaceFirst(RegExp('leg=[^&]*'), 'leg=walk'),
      link.replaceFirst(RegExp('leg=[^&]*'), 'leg=walk~~~%21%21'),
      // Cut off in the middle of a number, and an odd one out.
      link.replaceFirst(RegExp('leg=[^&]*'), 'leg=walk~~~__'),
      link.replaceFirst(RegExp('leg=[^&]*'), 'leg=walk~~~A'),
      link.replaceFirst(RegExp('leg=[^&]*'), 'leg=walk~~~${'_' * 40}A'),
      link.replaceFirst(RegExp('leg=[^&]*'), 'leg=walk~~~______D____D'),
    ]) {
      expect(TripRoute.read(text), isNull, reason: text);
    }
  });

  test('a long way becomes short and stays where it was', () {
    final random = Random(1);
    // A wave across the country, with the jitter of a road.
    final points = [
      for (var i = 0; i <= 30000; i++)
        LatLng(
          50 + i / 10000 + random.nextDouble() / 2000,
          19 + sin(i / 2000) / 2,
        ),
    ];
    final route = _route(legs: [TripLeg(points: points)]);
    expect('${route.link}'.length, lessThan(4000));
    final short = TripRoute.read('${route.link}')!.legs.single.points;
    expect(short.length, inInclusiveRange(20, 500));
    expect(short.first.latitude, closeTo(points.first.latitude, 0.00001));
    expect(short.last.longitude, closeTo(points.last.longitude, 0.00001));
    for (final point in points) {
      final near = short.map((s) => (s.latitude - point.latitude).abs());
      expect(near.reduce(min), lessThan(0.3));
    }
  });

  test('a rough line has at most 500 points', () {
    final random = Random(2);
    final route = _route(
      legs: [
        TripLeg(
          points: [
            for (var i = 0; i < 5000; i++)
              LatLng(50 + random.nextDouble(), 19 + random.nextDouble()),
          ],
        ),
      ],
    );
    final legs = TripRoute.read('${route.link}')!.legs;
    expect(legs.single.points.length, lessThanOrEqualTo(500));
  });

  test('moves to another time', () {
    final later = _route().startingAt(DateTime.utc(2026, 12, 27, 8));
    expect(later.start, DateTime.utc(2026, 12, 27, 8));
    expect(later.end, DateTime.utc(2026, 12, 27, 8, 40));
    expect(later.legs, hasLength(2));
  });

  test('has a web page for each way to travel', () {
    Uri page(TripMode mode) => _route(mode: mode).webLink;
    for (final (mode, engine) in [
      (TripMode.car, 'fossgis_osrm_car'),
      (TripMode.bike, 'fossgis_osrm_bike'),
      (TripMode.walk, 'fossgis_osrm_foot'),
    ]) {
      expect(page(mode).host, 'www.openstreetmap.org');
      expect(page(mode).path, '/directions');
      expect(page(mode).queryParameters, {
        'engine': engine,
        'route': '52.22971,20.98421;52.17000,21.05000',
      });
    }
    expect(page(TripMode.transit).host, 'api.transitous.org');
    expect(page(TripMode.transit).queryParameters, {
      'fromPlace': '52.22971,20.98421',
      'fromName': _home.name,
      'toPlace': '52.17000,21.05000',
      'toName': 'Work',
      'time': '2026-12-26T12:00:00.000Z',
    });
    const here = TripEnd(position: LatLng(1, 2));
    expect(
      _route(from: here).webLink.queryParameters.containsKey('fromName'),
      isFalse,
    );
  });
}
