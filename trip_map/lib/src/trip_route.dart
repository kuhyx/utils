import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:trip_map/src/line.dart';

/// A way to travel.
enum TripMode {
  /// By car.
  car,

  /// By public transport.
  transit,

  /// On foot.
  walk,

  /// By bike.
  bike,
}

/// Where a trip starts or ends.
@immutable
class TripEnd {
  /// The place at [position].
  const TripEnd({required this.position, this.name = '', this.zone});

  /// Where it is.
  final LatLng position;

  /// What it is called; empty for the place where the user was.
  final String name;

  /// Its time zone, as 'Europe/Warsaw'.
  final String? zone;
}

/// A part of a trip with one vehicle, or on foot.
@immutable
class TripLeg {
  /// A way along [points].
  const TripLeg({
    required this.points,
    this.color,
    this.label = '',
    this.onFoot = false,
  });

  /// The line on the map.
  final List<LatLng> points;

  /// The colour of the line as 0xAARRGGBB; null for that of the app.
  final int? color;

  /// The number of the bus, tram or train.
  final String label;

  /// Whether it is walked.
  final bool onFoot;
}

/// A trip from one place to another at a set time. [link] says all of it.
@immutable
class TripRoute {
  /// A trip that leaves at [start] and arrives at [end].
  const TripRoute({
    required this.from,
    required this.to,
    required this.mode,
    required this.start,
    required this.end,
    this.legs = const [],
  });

  /// Where it starts.
  final TripEnd from;

  /// Where it ends.
  final TripEnd to;

  /// The way to travel.
  final TripMode mode;

  /// When it starts.
  final DateTime start;

  /// When it ends.
  final DateTime end;

  /// Its parts, in order.
  final List<TripLeg> legs;

  /// The trip of a [link], or null when [text] is none: it may come from
  /// anywhere, so nothing in it is trusted.
  static TripRoute? read(String text) {
    try {
      final link = Uri.parse(text);
      if (link.scheme != 'osmtransit' || link.host != 'trip') return null;
      final all = link.queryParametersAll;
      String? value(String key) => all[key]?.first;
      final from = _readEnd(value, 'from');
      final to = _readEnd(value, 'to');
      final mode = TripMode.values.asNameMap()[value('mode')];
      final start = DateTime.tryParse(value('start') ?? '');
      final end = DateTime.tryParse(value('end') ?? '');
      final legs = [...?all['leg']?.map(_readLeg)];
      if (from == null || to == null || mode == null) return null;
      if (start == null || end == null || legs.contains(null)) return null;
      return TripRoute(
        from: from,
        to: to,
        mode: mode,
        start: start.toUtc(),
        end: end.toUtc(),
        legs: legs.nonNulls.toList(),
      );
    } on FormatException {
      return null;
    }
  }

  /// Opens the trip in Transit on a phone, and is how the trip is kept: only
  /// ASCII, its lines short enough for a small map.
  Uri get link {
    final lines = simplify([for (final leg in legs) leg.points]);
    return Uri(
      scheme: 'osmtransit',
      host: 'trip',
      queryParameters: {
        ..._writeEnd('from', from),
        ..._writeEnd('to', to),
        'mode': mode.name,
        'start': start.toUtc().toIso8601String(),
        'end': end.toUtc().toIso8601String(),
        'leg': [
          for (final (i, leg) in legs.indexed)
            [
              if (leg.onFoot) 'walk' else 'ride',
              leg.color?.toRadixString(16) ?? '',
              leg.label,
              writeLine(lines[i]),
            ].join('~'),
        ],
      },
    );
  }

  /// A web page with the same trip, for a device without Transit.
  Uri get webLink {
    final engine = switch (mode) {
      TripMode.car => 'fossgis_osrm_car',
      TripMode.bike => 'fossgis_osrm_bike',
      TripMode.walk => 'fossgis_osrm_foot',
      TripMode.transit => null,
    };
    if (engine != null) {
      return Uri.https('www.openstreetmap.org', '/directions', {
        'engine': engine,
        'route': '${_text(from.position)};${_text(to.position)}',
      });
    }
    return Uri.https('api.transitous.org', '/', {
      'fromPlace': _text(from.position),
      if (from.name.isNotEmpty) 'fromName': from.name,
      'toPlace': _text(to.position),
      if (to.name.isNotEmpty) 'toName': to.name,
      'time': start.toUtc().toIso8601String(),
    });
  }

  /// The same trip on another day or at another hour.
  TripRoute startingAt(DateTime time) => TripRoute(
    from: from,
    to: to,
    mode: mode,
    start: time,
    end: time.add(end.difference(start)),
    legs: legs,
  );
}

String _text(LatLng position) =>
    '${position.latitude.toStringAsFixed(5)},'
    '${position.longitude.toStringAsFixed(5)}';

Map<String, String> _writeEnd(String key, TripEnd end) => {
  key: _text(end.position),
  if (end.name.isNotEmpty) '${key}Name': end.name,
  '${key}Zone': ?end.zone,
};

TripEnd? _readEnd(String? Function(String) value, String key) {
  final numbers = [...?value(key)?.split(',').map(double.tryParse)];
  if (numbers case [final latitude?, final longitude?]) {
    final position = LatLng(latitude, longitude);
    if (!position.isValid) return null;
    return TripEnd(
      position: position,
      name: value('${key}Name') ?? '',
      zone: value('${key}Zone'),
    );
  }
  return null;
}

TripLeg? _readLeg(String text) {
  final parts = text.split('~');
  // Only the name of a line can have a ~ in it.
  if (parts.length < 4) return null;
  final points = readLine(parts.last);
  if (points == null) return null;
  return TripLeg(
    points: points,
    color: int.tryParse(parts[1], radix: 16),
    label: parts.sublist(2, parts.length - 1).join('~'),
    onFoot: parts.first == 'walk',
  );
}
