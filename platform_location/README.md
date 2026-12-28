# platform_location

Android location through AOSP's `LocationManager` (androidx
`LocationManagerCompat`, Apache-2.0), owned once for every app. It replaces
`geolocator`: `geolocator_android` links
`com.google.android.gms:play-services-location` (plus play-services-base,
-basement and -tasks, all non-free) even with `forceLocationManager: true`.
An APK built with this package has no `com/google/android/gms` classes.

In a web browser it asks the `Geolocation` `API`.

## Install

```yaml
dependencies:
  platform_location:
    git:
      url: https://github.com/kuhyx/utils
      ref: platform_location-v0.3.0
      path: platform_location
```

Android plugins auto-register, in the UI engine and in background engines
(a flutter_foreground_task service isolate) alike. The app declares
`ACCESS_COARSE_LOCATION` and, for GPS precision, `ACCESS_FINE_LOCATION`.

## API

```dart
import 'package:platform_location/platform_location.dart';

final loc = PlatformLocation.instance;
if (!await loc.isLocationEnabled()) { /* switch is off */ }
var perm = await loc.checkPermission();            // never prompts
if (perm != LocationPermissionState.granted) {
  perm = await loc.requestPermission(precise: false); // needs an Activity
}
final fix = await loc.currentLocation();           // throws PlatformException
final sub = loc.fixes(interval: const Duration(seconds: 2)).listen((f) {});
```

- `deniedForever`: refused and Android shows no rationale any more. A
  request reports it directly; `checkPermission` reports it only after this
  app has asked before (a prefs flag) and only with a foreground Activity,
  so an app's resume re-check keeps the state. Background engines see
  `denied`.
- Provider: GPS when fine location is granted and GPS is on; else the
  platform fused provider (Android 12+, AOSP), else network. No Play
  services fused provider.
- `currentLocation` falls back to the newest last-known fix, then throws
  `no_fix`. Stream errors: `unavailable`, `denied`, `provider_disabled`.
- `LocationFix`: `time` (UTC), `latitude`, `longitude`, `altitude` (0 when
  the provider has none), `accuracy` (m, 0 when unknown), `isMock`.
- `LocationFix.speed` gives the speed in `m/s`.
- `LocationFix.heading` gives the way the phone moves, as `degrees` from north.
- Both hold `null` when the phone does not know them.
- `compass()` gives a stream with the way the phone points.
  The phone needs no move for that.
  Each value gives the `degrees` from true north, from `0` to `360`.
  The phone sends about 50 of them each second.
  A phone with no such part ends the stream at once.

A web browser makes some of its own rules:

- The browser picks the time of each fix, so it skips `interval` and `precise`.
- `isLocationEnabled` gives `true` at all times.
- `deniedForever` means the user said no.
- `compass()` gives `magnetic` north, not true north.
- `iOS` sends no values.

Tests replace `PlatformLocation.instance` with a fake subclass.
