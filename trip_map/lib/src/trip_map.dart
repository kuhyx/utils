import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trip_map/src/trip_route.dart';

// The colours of the map in Transit.
const _blue = Color(0xff4285f4);
const _red = Color(0xffc5221f);

/// A still map with whole trips on it, drawn as Transit draws them.
class TripMap extends StatelessWidget {
  /// Shows [routes], which follow each other.
  const TripMap(this.routes, {required this.userAgentPackageName, super.key});

  /// The trips.
  final List<TripRoute> routes;

  /// The app that shows the map: OpenStreetMap wants to know who asks.
  final String userAgentPackageName;

  // The web page of an app may not load anything from other servers.
  static const _site = bool.fromEnvironment('SITE_APP');

  @override
  Widget build(BuildContext context) {
    if (_site || routes.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final legs = [
      for (final route in routes)
        for (final leg in route.legs)
          if (leg.points.isNotEmpty) leg,
    ];
    final bounds = LatLngBounds.fromPoints([
      for (final route in routes) ...[route.from.position, route.to.position],
      for (final leg in legs) ...leg.points,
    ]);
    return SizedBox(
      height: 220,
      // It lies in a list that scrolls, so it does not move by itself.
      child: IgnorePointer(
        child: FlutterMap(
          // Another trip needs another map: this one stays where it began.
          key: ValueKey(bounds),
          options: MapOptions(
            initialCameraFit: CameraFit.bounds(
              bounds: bounds,
              padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
              maxZoom: 16,
            ),
            backgroundColor: colors.surfaceContainerHighest,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.none,
            ),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: userAgentPackageName,
              // Without a network there are just the lines.
              tileProvider: NetworkTileProvider(silenceExceptions: true),
              tileBuilder: Theme.of(context).brightness == Brightness.dark
                  ? darkModeTileBuilder
                  : null,
            ),
            PolylineLayer(polylines: [for (final leg in legs) _line(leg)]),
            MarkerLayer(
              markers: [
                for (final route in routes)
                  _icon(route.from.position, Icons.trip_origin, _blue, 24),
                _icon(routes.last.to.position, Icons.place, _red, 40),
                for (final leg in legs)
                  if (leg.label.isNotEmpty)
                    _label(leg, MediaQuery.textScalerOf(context)),
              ],
            ),
            Align(
              alignment: Alignment.bottomRight,
              child: ColoredBox(
                color: colors.surface.withValues(alpha: 0.9),
                child: Text(
                  '© OpenStreetMap',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Color _color(TripLeg leg) => Color(leg.color ?? _blue.toARGB32());

  static Polyline _line(TripLeg leg) => Polyline(
    points: leg.points,
    strokeWidth: leg.onFoot ? 5 : 7,
    color: _color(leg),
    pattern: leg.onFoot
        ? const StrokePattern.dotted()
        : const StrokePattern.solid(),
    borderStrokeWidth: 1,
    borderColor: Colors.white,
  );

  static Marker _icon(LatLng point, IconData icon, Color color, double size) =>
      Marker(
        point: point,
        width: size,
        height: size,
        // The tip of the pin is on the spot.
        alignment: icon == Icons.place ? Alignment.topCenter : null,
        // A white edge, as the lines have: it is seen on a dark map too.
        child: Icon(
          icon,
          color: color,
          size: size,
          shadows: [
            for (final x in const [-1.5, 0.0, 1.5])
              for (final y in const [-1.5, 0.0, 1.5])
                Shadow(color: Colors.white, offset: Offset(x, y)),
          ],
        ),
      );

  // The ink that holds 7:1 on [color] (WCAG AAA), or null: then none does.
  static Color? _ink(Color color) {
    final light = color.computeLuminance();
    if (1.05 / (light + 0.05) >= 7) return Colors.white;
    return (light + 0.05) / 0.05 >= 7 ? Colors.black : null;
  }

  static Marker _label(TripLeg leg, TextScaler scaler) {
    final color = _color(leg);
    final ink = _ink(color);
    return Marker(
      point: leg.points[leg.points.length ~/ 2],
      width: scaler.scale(72),
      height: scaler.scale(24),
      child: Center(
        // A white edge, as the line under it has.
        child: ColoredBox(
          color: Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(1),
            child: ColoredBox(
              color: color,
              child: Padding(
                padding: const EdgeInsets.all(2),
                // A sign as on the vehicle. On a colour that no ink can be read
                // on, the colour is only the edge.
                child: ColoredBox(
                  color: ink == null ? Colors.white : color,
                  child: Text(
                    ' ${leg.label} ',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: ink ?? Colors.black,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
