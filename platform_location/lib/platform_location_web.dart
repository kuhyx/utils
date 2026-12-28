/// The browser half of `platform_location`: the W3C Geolocation API.
library;

import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/services.dart';
import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:platform_location/platform_location.dart';
import 'package:web/web.dart' as web;

/// [PlatformLocation] over `navigator.geolocation`.
class WebPlatformLocation extends PlatformLocation {
  /// Called by the generated web plugin registrant.
  static void registerWith(Registrar _) =>
      PlatformLocation.instance = WebPlatformLocation();

  // With no age allowed, [fixes] right after [currentLocation] stays silent
  // until the position changes.
  static final _options = web.PositionOptions(
    enableHighAccuracy: true,
    timeout: 30000,
    maximumAge: 10000,
  );

  static web.Geolocation get _geolocation => web.window.navigator.geolocation;

  /// Always true: a browser does not tell; a fix then fails as `unavailable`.
  @override
  Future<bool> isLocationEnabled() async => true;

  @override
  Future<LocationPermissionState> checkPermission() async {
    final status = await web.window.navigator.permissions
        .query({'name': 'geolocation'}.jsify()! as JSObject)
        .toDart;
    return switch (status.state) {
      'granted' => LocationPermissionState.granted,
      'denied' => LocationPermissionState.deniedForever,
      _ => LocationPermissionState.denied,
    };
  }

  /// A browser asks when a position is wanted, so this wants one.
  @override
  Future<LocationPermissionState> requestPermission({
    bool precise = true,
  }) async {
    final before = await checkPermission();
    if (before != LocationPermissionState.denied) return before;
    try {
      await currentLocation();
    } on PlatformException catch (e) {
      if (e.code == 'denied') return await checkPermission();
    }
    return LocationPermissionState.granted;
  }

  @override
  Future<LocationFix> currentLocation() {
    final fix = Completer<LocationFix>();
    _geolocation.getCurrentPosition(
      ((web.GeolocationPosition p) => fix.complete(_fix(p))).toJS,
      ((web.GeolocationPositionError e) => fix.completeError(_error(e))).toJS,
      _options,
    );
    return fix.future;
  }

  /// The browser decides how often; [interval] is not used.
  @override
  Stream<LocationFix> fixes({Duration interval = const Duration(seconds: 2)}) {
    late final StreamController<LocationFix> fixes;
    late int watch;
    fixes = StreamController(
      onListen: () => watch = _geolocation.watchPosition(
        ((web.GeolocationPosition p) => fixes.add(_fix(p))).toJS,
        ((web.GeolocationPositionError e) => fixes.addError(_error(e))).toJS,
        _options,
      ),
      onCancel: () => _geolocation.clearWatch(watch),
    );
    return fixes.stream;
  }

  /// Magnetic north. Silent in a browser that does not tell (all on iOS).
  @override
  Stream<double> compass() {
    late final StreamController<double> headings;
    final listener = ((web.DeviceOrientationEvent e) {
      final (alpha, beta, gamma) = (e.alpha, e.beta, e.gamma);
      // A computer has the event, but no sensor.
      if (alpha == null || beta == null || gamma == null) return;
      headings.add(
        headingOf(
          rotationOf(alpha, beta, gamma),
          turns: web.window.screen.orientation.angle ~/ 90,
        ),
      );
    }).toJS;
    headings = StreamController(
      onListen: () => web.window.addEventListener(_held, listener),
      onCancel: () => web.window.removeEventListener(_held, listener),
    );
    return headings.stream;
  }

  static const _held = 'deviceorientationabsolute';

  static LocationFix _fix(web.GeolocationPosition p) {
    final at = p.coords;
    final heading = at.heading;
    return LocationFix(
      time: DateTime.fromMillisecondsSinceEpoch(p.timestamp, isUtc: true),
      latitude: at.latitude,
      longitude: at.longitude,
      altitude: at.altitude ?? 0,
      accuracy: at.accuracy,
      speed: at.speed,
      // NaN while standing.
      heading: heading == null || heading.isNaN ? null : heading,
    );
  }

  static PlatformException _error(web.GeolocationPositionError e) =>
      PlatformException(
        code: switch (e.code) {
          web.GeolocationPositionError.PERMISSION_DENIED => 'denied',
          web.GeolocationPositionError.TIMEOUT => 'no_fix',
          _ => 'unavailable',
        },
        message: e.message,
      );
}
