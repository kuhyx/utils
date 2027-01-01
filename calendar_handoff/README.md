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

## No step of a task takes more than 15 minutes

A task can be long, but it has steps.
Each step takes 15 minutes or less.
So the user can do one step on a full day.
Each app that gives tasks to the user keeps this rule.
Your app names the steps of a long task:

```dart
await giveTasks({
  'tap': HandedTask(
    title: 'Change the tap',
    steps: [
      HandedStep('Take the old tap off', 15),
      HandedStep('Put the new tap on', 15),
      HandedStep('Look for leaks', 5),
    ],
  ),
});
```

`CalendarEvent` has `steps` too.
A step of more than 15 minutes stops your app in a test.
Each step of a task has its own name.
Your app keeps that name the same each day.
The Tasks app knows a done step by its name.
A script writes the same as lines in the text of the event: `- 15 min: Take the old tap off`.
The Tasks app cuts a long task with no steps into parts of 15 minutes.
Those parts have no names.

## A script has tasks too

A script can put events in `google-calendar-client` too.
Your app gives those to the Tasks app with `giveEventsOfOthers`.
The Tasks app then shows the list with the last change.

## Your app shows what to do

The Tasks app has the plan for each day.
Your app shows a task only on its day.
Your app gets the tasks of the day from the Tasks app.

```kotlin
val today = TodaysTasks.of(context) ?: return
for (task in today) remind(task.id, task.title, task.step)
```

On a free day the list has no tasks.
Your app then shows no message.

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
