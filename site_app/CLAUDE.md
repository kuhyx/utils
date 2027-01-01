# Browser versions for kuhy.duckdns.org/apps

Rule (kuhy, 2026-12-22): **every repo that is public on
GitHub works, as fully as it can, when deployed on his site.** Never a private or a local-only repo.
Never Books (`ksiegowosc`) either (kuhy, 2026-12-24): its demo came down, and its repo has a `skip`. Strangers open
`https://kuhy.duckdns.org/apps/<name>/` on a PC or a phone and use the real thing. No backend. Everything they
enter stays in their own browser. Nothing of kuhy's (notes, workouts, meals, money, books) is ever in the build.

## What a repo owes

A `[site_app]` table in `repo-contract.toml` (keys: `repo_contract/site_app.py`), or `skip = "<reason>"`.
Skip is only for repos with nothing a stranger could use in a browser: a library, an MCP server, private papers,
a client's site. "It needs a server today" is not a reason: port the logic.

    python3 ~/src/utils/site_app/publish.py --repo . --check   # build, leak scan, desktop + phone load
    python3 ~/src/utils/site_app/publish.py --repo .           # the same, then live

The programs here keep their paths, but run their compiled Dart twin, `../site_app_dart`. `UTILS_GATE=python` in
front runs the Python code. Change a rule in both, in one commit: the twin tests compare them.

Screenshots land in `~/.cache/site-apps/shots/<name>-{desktop,phone}.png`. Look at both.
Three Flutter or Godot builds run at once across all sessions; other builds never queue. With the board's shims first
on PATH its build queue decides alone, and all builds of one run keep one place there. An unchanged tree is not
built again, a commit of the same content included: `--check`, commit, publish is one build. Only what git ignores
can fool it: then add `--fresh`. In a Flutter repo, tests, other platforms' folders, a package's top-level `.md` files
and the `version:` line do not count as a change. A browser check that passed is not repeated for the same build.
Own Playwright script: drop `DISPLAY` and `WAYLAND_DISPLAY` from the browser's env, else a Godot canvas stays black.
The smoke test of an app has the same port each time. The build queue keeps a place only for the same command.

## What the platform does, and what it forbids

- `sandbox.js` goes first into each page and prefixes localStorage, sessionStorage, IndexedDB and caches with
  `app:<name>:`. It does not run in workers: a worker names its database `app:<name>:...` itself.
- `fonts.py` keeps the engine's own Flutter fonts (Roboto, Noto fallbacks for emoji and CJK) in `/apps/shared/fonts/`
  and `sandbox.js` sends its requests there. Nothing to do for those. A `google_fonts` package still needs its
  files bundled as assets.
- `one_response.py` folds styles, scripts and SVG pictures into each page, up to 13,500 packed bytes. A server
  sends about 14 KB before it waits for the browser, so such a page draws after one round trip. A script that does
  not fit stays a link: put the text and the layout in the HTML, not in that script. `publish.py` prints the size of
  the first answer. A script that reads `document.currentScript` also stays a link.
- The policy in `headers.py` blocks every request to another host. There are no exceptions, so bundle fonts,
  wasm, maps and sample data. A blocked request fails the smoke test.
- `scan.py` refuses kuhy's hosts, LAN addresses, home paths, keys and mail in the build. Remove the string from
  the site build; `allow` is for a false hit only.

## The same build as an Android app

For a repo with no phone app of its own. `android.py` packs the build that `publish.py` staged into an APK: one WebView
around it, offline, no INTERNET permission, about 5 seconds and no Gradle. In `repo-contract.toml`:

    [site_app.android]              # under its [site_app] table
    label = "Artgate"               # launcher name: letters only, 10 at most
    icon = "assets/icon"            # the default; three SVGs from testsAndMisc `python_pkg/app_icons`

- `publish.py` puts a changed app on the app store (`store.sh next`, then `add`), after the browser check and next to
  the site. `--check` only packs it, to `~/.cache/site-apps/android/<name>.apk`.
- `--check --debug-apk` makes one that `chrome://inspect` opens. Try it with `~/.claude/scripts/emulator_run.sh`.
- `phone_only = true` in the `[site_app]` table: never on the site. For a private repo.
- The package is `com.kuhy.<name>`, `-` as `_`. Never rename an app that is on the phone: its data stays behind.
- The page sees the live site's paths and policy. `android/bridge.js` makes downloads (to Downloads), the clipboard
  and the colour of the system bars work, and points a copied link to the app's own page at the live site. Pyodide and the packages that `loadPackage("...")` names go into the APK.
- A file input gives the page a copy of the picked file (`Picker.java`). Without the copy, a WebView gives the file
  no date, and a file kept in IndexedDB has 0 bytes after a restart.
- A release name list for a new app: `~/src/app-store/shelf/names/apps.json`.

## How to port

The build script gets `SITE_APP=1`, `SITE_NAME` and `SITE_BASE=/apps/<name>/`. Call it `scripts/build_site_app.sh`.
Build into its own folder (`build/site`), never into a `dist/` that something serves live.

- **Flutter:** `flutter build web --release --csp --no-web-resources-cdn --no-source-maps --no-wasm-dry-run
  --base-href "$SITE_BASE" --dart-define=SITE_APP=true -o build/site`. Read it as
  `const siteApp = bool.fromEnvironment('SITE_APP')`; being const, it lets the compiler drop the sync code and
  its URLs. `dart:io` goes behind a conditional import. A URL constant that pure Dart code still reaches must itself
  be `const x = siteApp ? '' : '...'`, or the scan finds it. In a fresh worktree run `flutter pub get` before
  `flutter analyze`. Format only the files you touched: `dart format lib` rewrites others. `web/index.html` often
  still says "A new Flutter project.": give it a real title and description. Copy from `~/src/todo`: files and
  pictures in IndexedDB (`lib/site/blob_*.dart`) and a download helper (`lib/site/download*.dart`).
  `--no-wasm-dry-run` saves over 3 minutes and 1 GB of RAM per build.
- **Vite / Astro:** pass the base path, use relative or base-aware links, replace each `/api` call with a store
  on IndexedDB or localStorage.
- **Godot:** the Web preset with `variant/thread_support=false`; saves in `user://` already land in IndexedDB.
  Touch must be able to do everything the keyboard and mouse do, and Godot turns only the first finger into a mouse.
  Add a third export preset "Site" with `custom_features="site_app"` and read it with
  `OS.has_feature("site_app")`; leave out `addons/app_errors`, dev tools and tests there. Put a `.gdignore` in
  `build/`. Quit buttons freeze a web page: hide them. At 390x844 an `expand` or `keep` stretch gives a tiny strip:
  either relayout for portrait, or turn the canvas with CSS so the game runs landscape in a portrait phone.
- **Python or shell:** give the visitor the useful core, not a brochure. Port the logic to TypeScript, or run the
  same Python in Pyodide 3.14, hosted for all apps at `/apps/shared/pyodide/` (`pyodide.py` puts it there):
  `await loadPyodide({indexURL: "/apps/shared/pyodide/"})`, `loadPackage` finds numpy, pillow and the rest. The page
  must paint before it loads (it is 5 MB). Files come in through a file picker or drop, results go out as a download.

- **A step that needs a model (Claude, a GPU):** the page builds the same prompt as the real tool, the visitor copies
  it into a chat of their own and pastes the answer back, and the app goes on from there with its real parser. Never
  a key field, a call to an API, or a made-up answer.
- **A tool that reads this PC (packages, logs, disks, folders):** the visitor gives a file, a folder or pasted command
  output of their own; an invented sample shows the result at once.

Rules for every port:

1. The normal build must not change: same behaviour, same tests, same data paths.
2. First open shows a usable app, not a login, a pairing screen or an empty error. Hide what cannot work
   (sync, PC lock, sensors, adb) instead of leaving a dead button. Name it in `limits`.
3. Sample data is invented. Never copy a real record from this PC, not even "anonymised".
4. A lock or guard app shows its whole flow without locking anything.
5. Saved data survives a reload. Prove it: enter something, reload, see it.
6. A phone at 390 px works by touch: no sideways scroll, targets of 44 px or more, the keyboard does not hide the
   field. Walk the main flow there, not only the first screen.
7. Assets must be allowed to be public. Check `CREDITS` or the source of each art, font, text and sound file.
