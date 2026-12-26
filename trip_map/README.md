# `trip_map`

This `Flutter` package keeps a trip of `osm-transit-planner` as one link.
It also shows the trip on a map in any app.

```dart
final trip = TripRoute.read(text);
if (trip != null) TripMap([trip], userAgentPackageName: 'com.kuhy.app');
```

`TripRoute.link` starts `osm-transit-planner` with the trip on a phone.
`TripRoute.webLink` shows the same trip on a web page.
A device without that app needs it.
`TripRoute.read` gives `null` for any other text.

The map does not move, so you can scroll a list past it.
You can put it in a button of your own.
