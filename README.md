# This repo holds the code that my apps share

kuhyx's apps share the code in these `libs`.
Each sub folder once had its own repo.
I moved each one in here and kept its full commit log.
Each sub folder's own `git log` shows its past from the days before the move.

## `crdt_sync_dart/` syncs the `Dart` apps

This `Dart` and `Flutter` package syncs data as a `CRDT`.
It has the `pub` name `crdt_sync`.
I don't post it on `pub.dev`, so apps pull it as a `git` `dependency`.
It holds the same `modules` and tests as `crdt-sync` (the `Python` package).
These apps pull it in:

- The app of `diet_guard` pulls it in.
- The `workout_app` of `screen-locker` pulls it in.
- The `phone_app` of `wake_alarm` pulls it in.
- `todo` pulls it in, and it keeps its notes in the `v0.2.0` `LogStore`.

An app pulls it in like this:

```yaml
dependencies:
  crdt_sync:
    git:
      url: https://github.com/kuhyx/utils
      ref: crdt_sync_dart-v0.10.0
      path: crdt_sync_dart
```

## `sync_settings_ui/` draws the sync screen

This package draws the shared `Flutter` `"Sync settings"` screen.
It has the `pub` name `sync_settings_ui`, and I don't post it on `pub.dev`.
It sends its main sync through `Firebase`.
It adds an optional slot for a local backup.
It has no `UI` for a `GitHub` `mirror`.
It holds pure `UI` plus a `FirebaseSyncController` `service layer`.
That code wraps the code that each app hands in.
Each app still holds its own code for the `keystore`.
Each app still holds its own code for the `Google` plug-in.
That code does the same job as it did before this package came.
These apps pull it in: `todo`, `diet_guard_app`, `workout_app`, and `wake_alarm/phone_app`.
`home_inventory` pulls it in for its own `"Sync settings"` route.

An app pulls it in like this:

```yaml
dependencies:
  sync_settings_ui:
    git:
      url: https://github.com/kuhyx/utils
      ref: sync_settings_ui-v0.1.0
      path: sync_settings_ui
```

## `relay_http_flutter/` puts a PC web app on the phone

You use the app on your phone. The app gets its data from your PC.
`relay_http_flutter/CLAUDE.md` shows the code.

## `phone_claude/` asks Claude on the phone

My apps use this when they cannot reach my PC.
It asks `Claude Code` or a small model on the phone.
You find the steps in [`phone_claude/README.md`](phone_claude/README.md).

## `fuzzy_search/` finds things in a list

You type some text. You get the things that match it. It finds them when you make
a slip too. You get at least one thing each time. `ts_core` has the same code for web apps.

## `google_account_token/` gets a `Google` key in one tap

This `Flutter` plug-in runs its code on `Android` and on no other `OS`.
On each other `OS` it gives back `null`.
It gets a `Google ID token` in one tap through `AccountManager`.
In the sync apps, it takes the place of `google_sign_in`.

An app pulls it in like this:

```yaml
dependencies:
  google_account_token:
    git:
      url: https://github.com/kuhyx/utils
      ref: google_account_token-v0.1.0
      path: google_account_token
```

## `platform_location/` finds where the phone is

This `Flutter` plug-in serves `Android` and the web browser.
On `Android` it finds where the phone is through the `AOSP` `LocationManager`.
It calls that through the `androidx` `LocationManagerCompat`.
It takes the place of `geolocator`.
On `Android`, `geolocator` links `play-services-location`, which is not free code.
Four apps pull it in: `umbrella`, `workout_app`, `pielgrzymka` and `osm-transit-planner`.
In a browser it asks the `Geolocation` `API`.

An app pulls it in like this:

```yaml
dependencies:
  platform_location:
    git:
      url: https://github.com/kuhyx/utils
      ref: platform_location-v0.3.0
      path: platform_location
```

## `calendar_handoff/` sends events to `google-calendar-client`

This `Flutter` package sends events to `google-calendar-client`.
It sends them to no other app.

An app pulls it in like this:

```yaml
dependencies:
  calendar_handoff:
    git:
      url: https://github.com/kuhyx/utils
      ref: calendar_handoff-v0.4.0
      path: calendar_handoff
```

## `trip_map/` shows a trip of `osm-transit-planner` on a map

This `Flutter` package keeps a trip as one link.
It draws the trip on a map in any app.
A tap on the link shows the trip in `osm-transit-planner`.

An app pulls it in like this:

```yaml
dependencies:
  trip_map:
    git:
      url: https://github.com/kuhyx/utils
      ref: trip_map-v0.1.1
      path: trip_map
```

## `crdt-sync/` syncs the `Python` apps

This `Python` package syncs data as a `CRDT`.
It has the package name `crdt_sync`, and I don't post it on `PyPI`.
It has the same design as `crdt_sync_dart`.
Both have `HLC` clocks and `LWW` for each field.
Both keep a drop for good with `sticky-delete` `tombstones`.
Two apps pull it in: `diet-guard` and `screen-locker`.

An app pulls it in like this:

```
crdt-sync @ git+https://github.com/kuhyx/utils@crdt-sync-v0.2.0#subdirectory=crdt-sync
```

## `guard-lib/` makes it hard to tamper with files

This `Bash` code holds the base tools that make it hard to tamper.
`guardctl` joins `chattr`, a `bind-mount`, a `systemd` watch, and `pacman` hooks.
The repo does not ship it as a package.
To install it, you run `guard-lib/install.sh` as root.
That script puts its files on the PC.
The script fills `/usr/local/bin` and `/usr/local/lib/guard-lib`.
It builds the same tool from `guard_lib_dart/` and runs that one.
To go back to `Bash`, you run it with `UTILS_GATE=python`.
It adds the `systemd units` and the `pacman` hooks too.
`steam-backlog-enforcer` pulls it in.
That repo needs a `clone` of this repo next to it, with `guard-lib/install.sh`.
The docs of `screen-locker` name it too.

## `vmbox/` runs a script on a test PC

`vm` starts an `Arch` PC on your own PC.
You run a script there and break what you like.
Then `vm reset` makes it new again.
The first run of `vm` builds the code in `vmbox_dart/`.
To go back to `Bash`, you set `UTILS_GATE=python`.
You find the steps in `vmbox/README.md`.

## `coverage_gaps/` lists the code that no test runs

`coverage-gaps` lists each line that did not run in your tests.
The first run builds the code in `coverage_gaps_dart/`.

## `app_errors/` takes in the error logs from my apps

This code takes in the shared app error logs on the PC.
It takes in the logs of slow waits too.
It reads the logs from `RTDB` and from a local queue.
It turns them into cards on the `todoImplementer` board.
A `systemd` `--user` `timer` runs it.
Three spots hold the code that sends the logs.
Those spots have the names `crdt_sync_flutter`, `gatelock`, and `godot_dev_tools/addons/app_errors`.
[`DOCS-app-errors.md`](DOCS-app-errors.md) gives the whole tale.

## `app_recorder/` lets my apps take notes on their own use

An app of mine notes each tap, text, and page.
It takes notes only when my PC turns them on.
Your copy of an app takes no notes at all.
My PC reads the notes to find what it can fix.
[`app_recorder/README.md`](app_recorder/README.md) shows what it writes.

## `gatelock/` locks a time slot and guards a log

This `Python` package backs a lock on a time slot.
It also guards a log with an `HMAC`.
So no one can change that log and hide it.
It has the package name `gatelock`, and I don't post it on `PyPI`.
`screen-locker`, `diet-guard`, and `wake-alarm` pull it in through `pip`:

```
gatelock @ git+https://github.com/kuhyx/utils@gatelock-v0.1.0#subdirectory=gatelock
```

## `music_theory/` builds sound from first rules

This package builds `music theory` from first rules as typed `Python`.
It has the package name `music_theory`, and I don't post it on `PyPI`.
It holds `pitch`, `tuning`, `scales`, `chords`, and `progressions`.
It holds a `numpy` `synth` too.
It holds a `Recipe` to `WAV` tool with a `degrade` step.
It tracks the book `"Music Theory for Programmers"` part by part.
`Luke Haas` wrote that book.
`python -m music_theory demo all --out DIR` writes one `WAV` for each part.
`roadside-assistance` pulls it in for its three `music beds`.
Each bed fits one state of that game's world.

An app pulls it in like this:

```
music_theory @ git+https://github.com/kuhyx/utils@music-theory-v0.1.0#subdirectory=music_theory
```
The folder `music_theory_dart/` holds the same tool in `Dart`.

## `sql_drills/` checks your `SQL`

It runs your `SQL` on a real `MySQL` or `PostgreSQL`.
Then it checks your rows.
The folder `sql_drills_dart/` holds the same tool in `Dart`.

## `game_recording/` makes a film of a test run

This package makes a film of one `session` of a game.
It has the package name `game_recording`, and I don't post it on `PyPI`.
It needs the `stdlib` and no more.
It makes the film of a test run from the PC.
The game does not host the code.
It stamps the game's own log points on the film.
A game sets it up with one `Config`.
The folder `game_recording_dart/` holds the same tool in `Dart`.

An app pulls it in like this:

```
game_recording @ git+https://github.com/kuhyx/utils@game-recording-v0.1.1#subdirectory=game_recording
```

## `unified-design-system/` keeps each app's look the same

The repo does not ship this code as a package.
It holds the fixed design `tokens` for `colors`, space, type, `radius`, and `shadow` rules.
It holds the ways to build them for each stack: `Flutter`, web, and `Tkinter`.
These rules make each of kuhy's repos look the same.
It holds parts with notes too (`components.html`, `button.html`).
You should read [`unified-design-system/README.md`](unified-design-system/README.md) first.
You should read `DOCS-tokens.md` first as well.
You need both of them before you touch a theme file in a repo.
You need them before you touch a `CSS` file or a style file too.
The `unified-design-system` skill in `Claude Code` just has a link to this folder.
That skill does not hold a copy.
The checks run the `Dart` code in `unified_design_system_dart/`.
With `UTILS_GATE=python` they run the old code.

## `ts_config/` sets one bar for each `TypeScript` repo

`@kuhyx/ts-config` sets the one `lint` and `TypeScript` bar for kuhyx's repos.
Each `TypeScript` repo pulls it in with `extends`.
It needs `pnpm` and no other tool, just like `ts_core` and `web_ui`.
It holds a strict `tsconfig.base.json`.
It holds `ESLint` `flat-config` sets.
`defineConfig()` stacks the sets `base`, `react`, `vitest`, `playwright`, and `boundaries()`.
`boundaries()` checks the code's `layers`.
It holds an `eslint/fast` set with no type checks.
The hooks of your code tool run that set.
It holds the base files for `Knip`, `jscpd`, and `Stryker`.
It is plain `JS`, and it needs no build step.
The `git` tag marks each new cut.
The package lists each plug-in as a `dependency`.
So the repos that pull it in don't list a plug-in.
A test repo holds one break for each kind of rule.
That test proves that each gate bites.

```jsonc
"devDependencies": {
  "@kuhyx/ts-config": "github:kuhyx/utils#ts_config-v0.1.0&path:/ts_config"
}
```

## `godot_dev_tools/` sends your notes from a game

`addons/dev_tools/` holds this `Godot` add-on.
It gives kuhy's games the `F12` `dev` mode for notes.
In that mode, you draw notes on the still frame.
Then you save a pack, and `feedback_inbox` turns it into a task.
A game mounts it at a fixed tag.
The game's own code stays a small host `object`.
You should read [`godot_dev_tools/README.md`](godot_dev_tools/README.md).

A game grabs the tag with a `shallow` `git clone`.
Then it mounts the add-on folder:

```
git clone --depth 1 --branch godot-dev-tools-v0.1.1 https://github.com/kuhyx/utils
# then you link or copy `godot_dev_tools/addons/dev_tools` to `res://addons/dev_tools`
```

## `devstats/` counts my work

You run `python -m devstats compare` from the root of the repo, with `PYTHONPATH=.`.
It counts kuhy's net lines of code per day, his commits, and his tags.
It counts them on spans of 30, 90, and 300 days.
It counts each repo in `~/src`.
It counts a `worktree` or a copy with a new log as one repo.
`devstats/excludes.py` drops lock files and files that a tool wrote.
It drops code from other repos and data files too.
It prints the counts next to the ones from [this page](https://veszelovszki.com/a/tpe/).
`--by-repo [N]` adds a top `N` table, but just in the shell.
The `--write` flag builds the file [`devstats/DOCS-comparison.md`](devstats/DOCS-comparison.md) from scratch.
The command runs the `Dart` code in `devstats_dart/`.
With `UTILS_GATE=python` it runs the old code.
