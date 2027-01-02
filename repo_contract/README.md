# repo_contract

Shared gate: every repo tells an agent how to run and test it, so nobody has to
explore. Enforced like the other shared gates (real gate in `~/src/utils`, a
thin shim per repo, pre-commit + CI).

## The contract

`CLAUDE.md` (or `AGENTS.md` that `CLAUDE.md` symlinks to) has a `## Commands`
section with one line per key, exactly `- <key>: \`<command>\``:

```markdown
## Commands

- run: `<command>` | n/a: library
- test: `<full suite>`
- test-changed: `scripts/test_changed.sh`
- lint: `<command>`
- coverage: `<command writing a report>`
- coverage-gaps: `coverage-gaps <report>`
```

Rules (all machine-checked):

1. All six keys present, once each. A value is a backticked command or
   `n/a: <reason>` / `n/a (<reason>)`. A bare `n/a` fails: n/a carries a reason.
2. `test-changed` invokes an existing, executable `scripts/test_changed.sh`-style
   script that runs only tests related to files changed vs HEAD, falls back to
   the full suite when it cannot map, and prints failures plus a one-line
   summary only.
3. `coverage-gaps` runs the shared lister `coverage-gaps <report>`
   (`~/src/utils/coverage_gaps`).
4. `test`, `test-changed`, `lint`, `coverage` are quiet: no `-v`/`--verbose`/
   expanded reporter, in the command or in the script's runner lines.
5. No placeholders (`<FILL IN>`, `TODO`, `...`).
6. If `test` is n/a, then `test-changed`, `coverage`, `coverage-gaps` are n/a
   too, and the repo must contain no tests (bounded scan).

## Use

```bash
~/src/utils/scripts/check_repo_contract.sh --repo <path>
cd ~/src/utils
scripts/dart_gate.sh repo_contract_dart bootstrap --repo <path>
scripts/dart_gate.sh repo_contract_dart bootstrap --repo <path> --write
scripts/dart_gate.sh repo_contract_dart sweep
```

The check gives 0 for a pass and 1 for a break.
It gives 2 when it cannot read the repo.
The `bootstrap` command shows the lines that the repo lacks.
With `--write` it adds them.
The `sweep` command writes `~/data/claude-scratch/repo-contract/SWEEP.md`.
With `--dry-run` it only shows the text.
With `--out PATH` it writes the text to that path.

The folder `repo_contract_dart` has the Dart code of this gate.
With `UTILS_GATE=python` the scripts run the old Python code here.

Bootstrap never overwrites: it appends the section (or inserts missing lines at
the end of an existing `## Commands`), creates `CLAUDE.md -> AGENTS.md` when
only AGENTS.md exists, and writes `scripts/test_changed.sh` only if absent.
Sources, in priority order: existing CLAUDE.md, `scripts/<key>.sh`, Makefile,
package.json (node only), CI workflows, stack defaults. Anything it cannot infer
is written as `<FILL IN>`, which the gate rejects until a human fills it.

A `run.sh` at the top sets the `run:` line.
A Flutter app in a folder like `app/` fills an empty `run:` or `test:`.
Then `scripts/test_changed.sh` runs that app's tests when you edit a file in it.

## Adding the gate to a repo

Run this on every new repo right after `git init` (idempotent):

```bash
~/src/utils/scripts/install_repo_contract_gate.sh <repo>   # --check to preview
```

The script adds these parts to the repo:

- It writes `scripts/check_repo_contract.sh`, a short file that calls the real gate.
- It adds the hook that runs on each commit.
- It starts the `## Commands` part and `scripts/test_changed.sh`.

The script gives back 1 while you still have a `<FILL IN>` to fill.
This repo holds the real gate, so you must not copy its `scripts/check_repo_contract.sh`.
The hook reads a commit that has `CLAUDE.md`, `AGENTS.md` or `test_changed.sh` in it.
It also reads a commit that has a screen file in it.
`hook_sync.py --apply` gives the new hook to each old repo.
Some repos never ran the script, so `sweep.py` finds them.

## GitHub runs no checks

No repo has a file in `.github/workflows` (kuhy set this rule on 2026-12-24).
GitHub has `Actions` off for each repo.
The gate (`no_actions.py`) fails a repo that has such a file.

- A git hook runs the fast checks.
- Each night, kuhy's PC runs the full tests of each repo.
- The night run takes the `nightly:` line of `CLAUDE.md`, else `gate:`, else `test:`.
- The app store builds the apps and ships them (`~/src/app-store/scripts/store.sh`).

## Websites: the AgentReady gate

Every website kuhy owns must pass `~/src/utils/agent_ready` (decided
2026-10-22). A repo is a website when `repo-contract.toml` has an
`[agent_ready]` table, or when detection finds a node web build: a `build`
script in package.json plus a Vite or Astro config or a root `index.html`.
`check.py` fails a detected repo that has no table. Keys:
`dist = "<build dir>"` with optional `build` and `install`, or
`url = "https://..."` for server-rendered sites, or `skip = "<reason>"` for a
repo that is not a website. `act = true` turns on the act checks.

For a site, the script adds three more parts:

- It writes the `[agent_ready]` table, but it keeps a table that you wrote.
- It writes `scripts/check_agent_ready.sh`, a short file that calls the real gate.
- It adds the `agent-ready` hook.

The gate builds the site and runs `agent_ready/check.sh dist|url`.
The gate makes a copy of the repo (`isolate.py`) and builds the site there.
So your live `dist/` keeps its files.
The hook checks a commit that has a web file (`web.DEFAULT_FILES`) in it.
You can set your own list with `files = "<regex>"`.
Each night, kuhy's PC runs `check_agent_ready.sh --strict --install` on each site.
With no `--strict`, the gate lets a site pass when the site is down.

## Public repos owe a browser version

kuhy made this rule on 2026-12-22.
A public repo has a `[site_app]` table in `repo-contract.toml`.
The table names the build for `kuhy.duckdns.org/apps/<name>/`.
Some repos have nothing to show. They write `skip = "<reason>"`.
`site_app/CLAUDE.md` shows the steps.

CI fails a public repo that has no table.
GitHub tells CI if the repo is public.
`sweep.py` asks `gh` for the same fact.
The local hook does not know it.
The hook checks only a table that is there.
A private repo owes nothing.

## Apps share one look

kuhy made this rule on 2026-12-25.
Each app must use only the shared parts.
You can not turn the check off.
Two sites keep their own look: `kaliszpsycholog-site` and `teatr-pw`.
You must not change them.
`unified-design-system/DOCS-components.md` lists the parts.
You must first add a new part to the shared code.

A Flutter app must pin `design_system` `0.7.6` or later.
A site must pin `web_ui` `0.7.0` or later.
A page with no build holds a copy of `web_ui/dist/ui.css`.
You must not change that copy.
`web_ui/released.json` holds the sum of each version.
The check reads the copy and finds its sum in this list.

The check names each line that draws a box of its own.
It also names each part that has its own size or fill.
It names a button that a box or a `Row` makes too big.
It names a word button that has no words.
It reads only the files that git tracks.
It does not read the tests.
`component_styles.py` holds the check.
`component_dart.py` reads the Flutter code.
`component_css.py` reads the web code.

## Apps use one word

kuhy made this rule on 2026-12-30.
Each part of a screen must use one word or no word.
The rule reads each name, button, hint and message.
It does not count the name of the app.
You can put one word next to an image.
You can also show what a click does: `AppTip` in `design_system`, `data-demo` in `web_ui`.

The rule does not read the log or the tests.
The phone can read a long text to him.
The code gives this text the name `spoken`.
The screen must not show it.

A repo can hold text that kuhy wants to read.
It names the files and says why.
`names` holds the names of apps and the commands that he types:

```toml
[one_word]
names = ["Token Lens", "mpv-watch-tracker setup"]
content = ["src/lessons/**"]
reason = "the lessons are what the app is for"
```

This command lists each text that is too long:

```bash
~/src/utils/scripts/dart_gate.sh repo_contract_dart one_word --repo <repo>
```

A hook reads each file that Claude edits, in each repo.
It names the long texts that the edit wrote, and Claude cuts them.
The commit check stops a repo that has a long text.
The file `one_word.py` has a list of old apps that still wait: `_WAITING`.
You must not add a repo to this list.

`one_word.py` holds the rule.
`one_word_hook.py` holds the hook.
`one_word_code.py`, `one_word_python.py` and `one_word_markup.py` read the files.

## Where apps put dates

An app gives its dates to `google-calendar-client`.
The Flutter package `calendar_handoff` does it.
`calendar_app.py` finds code that gives them to `Google Calendar` or to Android.
Tests and docs may name those two.
A repo writes `[calendar] skip = "<why>"` in `repo-contract.toml` to turn this off.

## New Godot games load `godot-feedback`

The repo `godot-feedback` holds a tool for Godot games.
With it, kuhy hits a key and draws on the game what is wrong.
`~/src/godot-feedback/mount.sh <game>` links the tool, and its guide shows the code.
`godot_feedback.py` checks each repo with a first commit on `2027-01-02` or later.
A repo writes `[godot_feedback] skip = "<why>"` in `repo-contract.toml` to turn this off.

## Flutter apps: no Google non-free sign-in

A repo with a `pubspec.yaml` beside an `android/` dir (root or one level
down) also gets `scripts/check_no_gms_signin.sh` (a shim) and the always-run
`no-gms-signin` hook (`install_gms.py`). The shared gate fails on
google_sign_in / play-services-auth / googleid in pubspec.lock or gradle, or
in a built APK with `--apk`; apps use `google_account_token` instead.

## Flutter apps: the launcher rules

Decided by kuhy 2026-10-23 (`launcher.py`). They apply to every tracked
`pubspec.yaml` whose `dependencies:` pull in the Flutter SDK and that has an
`android/` dir beside it, at the root or nested (`app/`, screen-locker's
`stronglift_replacement/workout_app`). Violations are prefixed `launcher:`
(or `launcher [<app dir>]:` for a nested app).

1. **Launcher name** (`launcher_label.py`): `<application android:label>`
   of the main manifest matches `^[A-Z][A-Za-z]{0,9}$`, and so does the
   `android:label` of any activity or alias with a MAIN + LAUNCHER filter
   (it overrides the application label on the launcher). A literal,
   `@string/<name>` and `${placeholder}` are all resolved. A placeholder is
   checked at every `manifestPlaceholders` assignment in
   `android/app/build.gradle[.kts]`, except inside a variant that sets
   `applicationIdSuffix`: rule 3 hides that variant from the launcher.
   Anything unresolvable fails. The rules and messages mirror testsAndMisc
   `python_pkg/app_icons/labels.py`.
2. **Desktop name**: every tracked `*.desktop` file in the repo has a
   `[Desktop Entry] Name=` that passes rule 1.
3. **Hidden variants** (`android_manifest.py`): a buildType or flavor whose
   own gradle block sets `applicationIdSuffix` needs
   `android/app/src/<variant>/AndroidManifest.xml` removing the LAUNCHER
   category (`tools:node="remove"` on the `<category>`) from each launcher
   activity. MAIN must stay, so `am start -n` still works.
4. **Icon size** (`png_ink.py`, stdlib only): `assets/icon/icon_foreground.png`,
   when present, is 8-bit RGBA 1024x1024. Its furthest inked pixel
   (alpha > 127) sits 340px ±1% from the ink-box centre, and that centre is
   within 2px of (512, 512). This is the shared generator's `fit.py`
   measurement. An app that cannot ship the PNG declares
   `[launcher_icon] skip = "<reason>"` in a `repo-contract.toml` beside its
   pubspec, and the reason is required.

A repo whose apps nobody works on any more (the archive) opts out of all four
rules with `[launcher] skip = "<reason>"` in the `repo-contract.toml` at its
root. The table does nothing in a subfolder, and the reason is required.

The hook's `files:` line also names the files that these rules read.
You find that line in `pre-commit-snippet.yaml`.
A new run of the script does not change an old hook.
This command brings the line up to date in the repos:

```bash
scripts/dart_gate.sh repo_contract_dart hook_sync [--apply] [REPO ...]
```

Without `--apply` it only shows what it would change.

## Tests

```bash
PYTHONPATH=. python -m pytest repo_contract/tests -q --cov=repo_contract --cov-branch --cov-fail-under=100
```
