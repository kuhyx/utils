# Port to Dart: progress

The rules, the list and the order are in `DOCS-dart-port.md`.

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
| 12. `agent_ready` | ported 2026-12-31 as `agent_ready_dart`: the same report on 24000 random build folders, on all 149 build folders in `~/src` and on 7 live sites. `check.sh` runs it. The differences, all on broken input, are in its `CLAUDE.md`. Fixed in both: a catalog that is only `null` passed |
