# site_app (Dart)

Dart twin of the Python programs in `../site_app`: same staged pages, same scan, same catalog, same APK, same browser check. What they do and why stays in `../site_app/README.md` and `../site_app/CLAUDE.md`. `../site_app/{publish,smoke,pyodide,serve}.py` keep their paths and run this one compiled; `UTILS_GATE=python` runs the Python code in them.

`site_app publish|smoke|pyodide|serve`. It needs `SITE_APP_UTILS`, the root of utils: `sandbox.js` and `android/` stay in `../site_app`. The policy of `headers.py` is a copy here; the whole-program test fails when they differ. `SITE_APPS_DIR` and `SITE_APPS_URL` move the live site.

A test never writes to the live site, the app store or the release key: give `Place` a temporary `HOME` and `SITE_APPS_DIR`, as `test/rules_test.dart` does, and fakes for the SDK tools, as `test/whole_twin.dart` does.

The browser check runs as a process of its own, `uv run -q --script ../site_app/smoke.py URL`: the build queue of the board knows a small tool only by that command.

Differences from Python, on purpose:

- A network error or a missing key file is a refusal in one line, not a traceback.
- A page that is a link is left to the scan.
- A folder without an index is a 404, not a list of files.

A new rule goes into both twins in one commit; the twin tests fail if they differ.

## Commands

- test: `dart test` (cold about 29 s; before the split of the whole runs in four files, 57 s; `test/twin_test.dart` and `test/whole_twin_*_test.dart` (rounds of `whole_twin.dart`) give random builds and repos to both twins; `SEED` and `ROUNDS` change them; `test/smoke_test.dart` starts a real Chromium)
- run: `SITE_APP_UTILS=.. dart run site_app publish --check --repo REPO`
