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

## Kuhy's Tasks app gets the tasks from your app

Kuhy's Tasks app finds each app that has this package.
It shows what the app gave to `keepInCalendar`.
It does this without `google-calendar-client` too.
Your app needs no new code for it.
Some tasks have no place in `google-calendar-client`.
Your app gives them to the Tasks app with `giveTasks`:

```dart
await giveTasks({
  'call': HandedTask(title: 'Call the owner', deadline: day),
});
```

A script can put events in `google-calendar-client` too.
Your app gives those to the Tasks app with `giveEventsOfOthers`.
The Tasks app then shows the list with the last change.

## The user taps a task

A tap there starts your app and gives you the key.
`listenForTodo` calls you with it.

```dart
await listenForTodo((key) => openMyPageFor(key));
```

Your `AndroidManifest.xml` needs this:

```xml
<intent-filter>
    <action android:name="com.kuhy.OPEN_TODO"/>
    <category android:name="android.intent.category.DEFAULT"/>
</intent-filter>
```

If you leave it out, your app shows its first page.
