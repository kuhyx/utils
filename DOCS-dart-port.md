# Port to Dart: utils

The first section is kuhy's own text, copied word for word from note 619950a8. Later parts and notes copy from it: do not reword it.

## The rules (word for word)

Goal (kuhy, 2026-12-30): all of kuhy's own non-game code is Dart/Flutter, backends included; all games are Godot. Go slowly: one library or one app at a time. Plain Dart; no rewrite of what already is Dart.

Never touch: cleanup-plate, kado-no-akari, teatr-pw, kaliszpsycholog-site, nomacs, blender_mcp, become-a-car, archive. Do not break what these take from utils.

Stays in its own language: CS2 server plugins (C#); mpv scripts and game mods (Lua or what the host loads); Python workers that need torch/transformers (Dart drives them); Android native code that services and system hooks need (Kotlin/Java); Magisk scripts (shell); spellcode's player spells (Python). A Go-only library is not a reason to stay: write the Dart library.

Rules for each port:
- Write the Dart code next to the old one. Delete the old code only when the Dart one passes the same tests and nothing uses the old one.
- Keep data, sync and file formats, so old and new run side by side.
- Lock apps (screen-locker, diet-guard, leetcode-guard, wake-alarm, book-guard, home-guard): a bug may lock kuhy out or stop enforcing. Never switch the live service until parity tests pass for lock, unlock and failure cases, and keep a way back.
- MANDATORY order: do the parts below from top to bottom.

## How to read the tables

- Users come from a scan of `~/src` on 2026-12-31 (pins, `subdirectory=`, imports, paths; docs and lock files left out). Scan again before you delete anything.
- LOC is Python or shell without tests.
- **ports**: gets a Dart package. **stays**: never ported. **retires**: a Dart twin exists, so nothing new is written; it goes when its last user has moved.
- An app that pins a git tag keeps working after the old code leaves main. Hooks, services and `~/.claude/hooks` run the files of the `~/src/utils` checkout: for them a path must live on.

## Conventions

- The Dart package sits next to the old one as `<lib>_dart/`, with the pub name `<lib>` (as `crdt_sync_dart` does). Tag: `<lib>_dart-v<version>`.
- Pure Dart, no Flutter, unless it draws a window. No `print` in library code.
- Parity: old and new read the same fixture files (as `fuzzy_search/test/cases.json` does), written by the old code. Files on disk are compared byte for byte, and each side must read what the other wrote.
- A command keeps its name, flags, exit codes and output. A hook keeps its path: `scripts/check_*.sh` stays as a thin launcher of the Dart program.
- Hooks run on every commit, so they run compiled (`dart compile exe`), never through `dart run`.
- A gate is started by `scripts/dart_gate.sh`: compiled once per state of its source, `UTILS_GATE=python` is the way back, and without dart the Python check runs. No app pins a gate, so it takes its packages by path and gets no tag.
- Way back for a live command or service: the old one stays installed, and one switch in the launcher or unit goes back to it.
- One library per step: port, parity tests, commit. Switching a live user is a step of its own.

## Libraries diet-guard needs (first)

In this order: each one needs only those above it.

| # | Library | LOC | Needs | Users | Verdict |
|---|---|---|---|---|---|
| 1 | `holds` | 257 | - | cs2-coach, cs2-guard, diet-guard, screen-locker, universal-todo-lock | ports: small, no dependencies |
| 2 | `earned_time` | 3719 | reads the `focus_project` ledger if that is there | book-guard, digital-wellbeing, screen-locker, testsAndMisc, tutor, `gatelock` | ports: pure logic. diet-guard needs it through `gatelock`. Its late import of `focus_project` becomes an argument, as `focus_project` needs `earned_time` |
| 3 | `crdt-sync` | 5835 | - | 17 repos, all lock apps but leetcode-guard | retires: `crdt_sync_dart` is the twin. Step: list what only the Python one has, add that to the Dart one |
| 4 | `kuhy_credit` (Python part) | 1200 | - | 17 repos | ports: the terminal line and the generator. The Tk part retires for the Flutter part. The web, Godot, LaTeX and shell parts stay: each lives in its host |
| 5 | `freedays` | 1398 | `crdt-sync`, `kuhy_credit` | 9 repos, 5 of them lock apps; `freedays-sync` timer | ports: signed state shared by the locks |
| 6 | `sickdays` | 2825 | `crdt-sync`, `freedays`, `kuhy_credit` | 7 repos; `sickdays-sync` timer, desktop entry | ports: signed state shared by the locks |
| 7 | `rtdb_relay` (Python part) | 1364 | `crdt-sync` | 8 repos | ports: the PC side (server, lease, unlock, HTTP bridge). `rtdb_relay/dart` has the phone side, but it needs Flutter, and a worker must compile without it: so a new package, `rtdb_relay_dart` |
| 8 | `gatelock` | 9763 | `earned_time`, `freedays`, `sickdays`, X11 | 12 repos, every lock app; `evening-gates` service | ports last: the lock itself. Split below |

`gatelock` in steps, each with its own tests:

1. Logic with no screen: config, claims, queue, arbiter, evening chain and state, log integrity, error spool, agent release.
2. X11 through `dart:ffi` (Xlib, XRandR): outputs, grab probe, VT, keyboard. Plain Dart, no Tk.
3. The windows: Flutter Linux, one per output, with grab, focus and recovery.
4. Lock, unlock and failure tests of both versions on a nested X server: crash, lost grab, unplugged screen, second lock app, VT switch, dead sync. No live service moves in utils: each lock app switches in its own note.

## The rest (after that)

| # | Library | LOC | Users | Verdict |
|---|---|---|---|---|
| 9 | `home_paths` | 299 | hook of utils | ports: a gate, no dependencies |
| 10 | `file_length` | 674 | `md_naming` | ports only the file walk and tables that `md_naming` uses. The 250-line cap was dropped on 2026-11-27 |
| 11 | `md_naming` | 925 | hook in 44 configs | ports |
| 12 | `agent_ready` | 1372 | 8 repos, hook | ports |
| 13 | `dep_freshness` | 3870 | hook in 50 configs | ports |
| 14 | `repo_contract` | 4365 | hook in 78 configs, `one_word.py` in `~/.claude/hooks` | ports: the largest gate |
| 15 | `todo_hooks` | 1273 | hooks in about 40 repos, `todo-drift` timer | ports |
| 16 | `plain_docs` | 1170 | hook in 52 configs, `~/.claude/hooks` | ports the rules. The spaCy parse stays a Python worker that Dart drives: its models have no Dart runtime (same case as torch) |
| 17 | `scripts` | 1994 | hooks and deploys of 21 repos | see the shell table |
| 18 | `focus_project` | 2893 | book-guard, digital-wellbeing, tutor; harvest timer | ports; needs `earned_time` |
| 19 | `app_errors` | 781 | ingest timer; feeds todoImplementer | ports; needs `crdt-sync`, `kuhy_credit` |
| 20 | `feedback_inbox` | 818 | path and timer units | ports; needs `kuhy_credit` |
| 21 | `omniroute_offload` | 1489 | omniroute-tetris-test, two timers, a `Read` hook | ports |
| 22 | `site_app` | 1334 | 36 repos | ports the Python. The Java WebView shell is Android native code and stays until the web apps it wraps are Flutter |
| 23 | `flutter_web_drive` | 1357 | E2E of `kuhy_credit`, MCP | ports |
| 24 | `game_recording` | 1591 | fifteen-dollar-siege | ports: it runs outside the game, so it is not game code |
| 25 | `music_theory` | 3642 | cleanup-plate, fifteen-dollar-siege, herosi, roadside-assistance, screen-locker | ports, numpy parts by hand; compare the sound sample by sample. cleanup-plate pins `music-theory-v0.1.0`: never move or delete that tag |
| 26 | `sql_drills` | 1684 | testsAndMisc, tutor | ports the engine; the SQL and JSON drills stay as data |
| 27 | `devstats` | 766 | run by hand | ports |
| 28 | `coverage_gaps` | 378 | none found | ports last. The coverage command was dropped on 2026-11-27, so ask kuhy first if it can go |
| 29 | `unified-design-system` (scripts) | 1474 | 20 repos read its tokens | ports the check scripts. Tokens, SVG and spec pages stay: data |
| 30 | `gate_cap` | 484 | git hooks of every repo, `gate-cap` timer | ports `gate_budget.py`; shell below |
| 31 | `guard-lib` | 904 | digital-wellbeing, testsAndMisc, pacman hooks | ports; runs as root, so treat it like a lock app |
| 32 | `vmbox` | 3602 | digital-wellbeing, wake-alarm | ports the host side. `guest/` stays shell: it sets up a bare VM that has no Dart |

## Stays or retires

| Library | Users | Why |
|---|---|---|
| `godot_dev_tools` | cleanup-plate, fifteen-dollar-siege | stays: GDScript, and games are Godot |
| `ts_config` | foss-audit, kaliszpsycholog-site | stays: lint setup for TypeScript, and kaliszpsycholog-site is never touched |
| `ts_core` | 6 web repos | retires: `fuzzy_search` is the twin of its search. Its clock and seeded random move with the web app that uses them |
| `web_ui` | 16 repos, archive among them | retires: `design_system` is the twin. archive pins `web_ui-v0.5.0`: keep that tag |
| `firebase` | the sync of all apps | stays: JSON rules and one render script |
| `system_one` | none | nothing tracked in git, only a leftover folder in the checkout |
| Kotlin in `google_account_token`, `platform_location`, `calendar_handoff`, `phone_claude`, `kuhy_credit` | Flutter apps | stays: Android native code behind Dart plugins |

Already Dart, nothing to do: `calendar_handoff`, `crdt_sync_dart`, `crdt_sync_flutter`, `data_transfer_flutter`, `design_system`, `fuzzy_search`, `github_device_auth`, `google_account_token`, `phone_claude`, `platform_location`, `relay_http_flutter`, `sync_settings_ui`, `trip_map`.

## Shell scripts

| Scripts | Verdict |
|---|---|
| `scripts/gate_stamp*.sh`, `gate_stamp_hooks.py` | ports: it decides which gates may be skipped |
| `scripts/check_no_binaries.sh`, `check_no_crdt_sync_override.sh`, `check_no_gms_signin.sh`, `check_subproject_scope.sh` | ports: they hold the check itself |
| `scripts/dep_freshness_changed.sh`, `check_dependency_freshness.sh` | ports with `dep_freshness` |
| `scripts/deploy.sh`, `test_all.sh`, `test_changed.sh`, `run_subproject_tests.sh`, `provision_firebase_android.sh` | ports: they hold logic |
| Other `scripts/check_*.sh`, `todo_hooks.sh`, each `scripts/check_coverage.sh`, `agent_ready/check.sh`, `dep_freshness/templates/delegate.sh`, the `repo_contract/templates/*.shim.sh` | stay: thin launchers. About 80 configs call them by path |
| `repo_contract/templates/` (`flutter.sh`, `go.sh`, `python.sh` and so on) | stay: small templates that are copied into other repos |
| Every `install*.sh`, `focus_project/install_harvest.sh`, `rtdb_relay/scripts/install_http_bridge.sh` | stay: installers. Their checks move into the program they install |
| `gate_cap/gate_cap.sh`, `fit.sh` | stay for now: they wrap every git hook, and a broken wrapper blocks every commit. Port them last |
| `guard-lib/guardctl`, `lib/*.sh`, `verify-stage1.sh` | ports; the two pacman hook scripts stay as launchers |
| `vmbox/bin`, `vmbox/lib` | ports; `vmbox/guest` stays |
| `crdt-sync/tool/*.sh`, `devstats/run.sh` | ports with their library |
| `firebase/render_rules.sh`, `godot_dev_tools/*.sh`, `kuhy_credit/godot/*.sh`, `phone_claude/scripts/test_android.sh` | stay: they start another tool |

## Never-touch repos: what must keep working

- cleanup-plate: tag `music-theory-v0.1.0`, `godot_dev_tools`, the `dependency-freshness` hook.
- teatr-pw: the hooks `plain-docs` and `dependency-freshness`.
- kaliszpsycholog-site: the hooks `agent-ready`, `dependency-freshness`, `md-naming`, `plain-docs`, `repo-contract`, and `ts_config-v0.1.3`.
- archive: the paths `agent_ready`, `repo_contract`, `site_app`, and `web_ui-v0.5.0`.
- nomacs, blender_mcp, become-a-car, kado-no-akari: nothing found.

## Progress

| Step | State |
|---|---|
| 0. This list | done 2026-12-31 |
| 1. `holds` | ported 2026-12-31 as `holds_dart` 0.1.0; no app uses it yet |
| 2a. `python_compat_dart` 0.1.0, new | done 2026-12-31: Python's JSON text, the row signature, days, floats and ISO times, shared by the ports |
| 2. `earned_time` | ported 2026-12-31 as `earned_time_dart` 0.1.0, every day and 4400 random homes equal to Python; no app uses it yet |
| 3. `crdt-sync` | library done 2026-12-31 as `crdt_sync_dart` 0.15.0: headless files, key cache, checked cleanup; each side reads the files of the other. The setup tools too, in `crdt_sync_dart/tool`. Not ported: `migrate_github_to_firebase.py`, a one-time move that is done; a new run would write old data over new. The Python tools stay: about 35 files in `~/src` call them by path |
| 4. `kuhy_credit` | ported 2026-12-31 as `kuhy_credit_dart` 0.1.0: the terminal line and the generator; 600 random sources give the same files. It has its own pub name, as the Flutter part has `kuhy_credit`. `test_all.sh` still runs the Python check |
| 5. `freedays` | ported 2026-12-31 as `freedays_dart` 0.1.0: 1500 random commands give the same output, pool and trail. Four differences, on purpose, are in its `CLAUDE.md`. `day_pool.dart` in it is the shared part for `sickdays`; no app uses it yet |
| 6. `sickdays` | library and command ported 2026-12-31 as `sickdays_dart` 0.1.0: 1500 random commands give the same output, pool and trail. The window is `sickdays_picker` 0.1.0, a Flutter Linux program with the panel as a widget for screen-locker. The live `sickdays` command is still the Python one |
| 7. `rtdb_relay` | ported 2026-12-31 as `rtdb_relay_dart` 0.1.0: requests, claims, unlock, sign-in and the HTTP bridge. 1500 random requests give the same answer as the Python bridge. The phone package is untouched: a change there needs a new `crdt_sync` pin in every app. The live bridges still run Python |
| 8. `gatelock` | 8.1 done 2026-12-31 in `gatelock_dart` 0.1.0: signed state, claims, turns, the evening chain, error reports. Python and Dart share the files and see the locks of each other. 8.2 done 2026-12-31: monitors, grab, VT, step-back, preemption, the credit watch, the rationed escape, the wait for X and the stall watch, in plain Dart. The grab goes through GTK's own X connection. 8.3 done 2026-12-31 as `gatelock_window` 0.1.0, in Flutter: one window over all monitors with a surface on each, the strip, and the start and end of the program. 8.4 done 2026-12-31: `gatelock_window/scripts/verify_nested.sh` runs both versions, alone and mixed, on hidden X servers: 29 cases, all hold. The three differences are in its `CLAUDE.md`. No lock app uses it yet, and the Python one stays until each has switched |
| 9. `home_paths` | ported 2026-12-31 as `home_paths_dart`: the same report on 4000 random files and on all of `~/src`. The hook runs it, 17 ms per run |
| 10. `file_length`, 11. `md_naming` | ported 2026-12-31 as one package, `md_naming_dart`, as `md_naming` was the only user of the walk and tables: the same report on 2000 random files and in 101 repos. The hook runs it. Not ported: `migrate/`, a one-time move that is done, and `stale.py`, an empty stub that old CI steps call |
