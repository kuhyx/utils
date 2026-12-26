# `calendar_handoff`

This `Flutter` package sends events to `google-calendar-client`.
It sends them to no other app.

```dart
await addToCalendar([
  CalendarEvent(title: 'Research', start: start, end: end, weeklyUntil: last),
]);
await keepInCalendar({
  'due ZUS': CalendarEvent.allDay(title: 'Pay ZUS', day: day),
});
```

`addToCalendar` shows the events, and you add them with one tap.
`keepInCalendar` needs no tap.
It makes the events there the same as the list you give.
It needs `google-calendar-client` `0.1.8`.
An event can also hold the link of a trip from `trip_map`.
`google-calendar-client` `0.1.10` shows its map.
Both give `false` when that app is not there.
