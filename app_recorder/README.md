# `app_recorder`

This code lets an app of mine take notes on its own use.
It asks for no rights, and it sees no app but its own.
My PC turns it on.
Your copy of an app takes no notes at all.

## You add one line

`Flutter` starts the code, so the app needs no call.

```yaml
dependencies:
  app_recorder:
    git:
      url: https://github.com/kuhyx/utils
      ref: app_recorder-v0.1.0
      path: app_recorder
```

## My PC turns it on with a file

The app seeks the file `on` each time I start it.
The code takes no notes when that file is not there.
`adb` writes the file, and no other app can do that.

```text
/sdcard/Android/data/<app>/files/recorder/on

{"secret": "log ?in",   a page with such a name leaves no trace
 "only": "time",        only the time in the app counts
 "displays": "all"}     a hidden display counts, too: for tests
```

## It writes notes and shots

The app starts a new log file after ten minutes.
It takes a shot when the page has changed.
A shot shows no keys and no other app.

```text
log/<time>.jsonl     {"t": seconds, "kind": ..., "app": ...} a line
  start, leave       the app came to the front, or left it
  window             title: the page, with its tab
  alive              nothing new for a minute, but still there
  ui                 what: tapped or held; label: the button; page;
                     x, y: where, on a screen of w by h;
                     dead: nothing there reacts to a tap
  touch              a swipe from x, y to "to"
  text               text: what was typed; view: the name of the field
  broken             error: why the notes stopped; the app goes on
shots/<ms>.webp      the app's own surface, 540 wide, 2 s apart or more
```

## It leaves some things out

It never notes what you type in a `password` or `code` field.
It takes no notes on a page that holds a web page.
It takes no shot of a film.

## You test it with one call

```sh
flutter test --coverage && scripts/check_coverage.sh coverage/lcov.info 100
```
