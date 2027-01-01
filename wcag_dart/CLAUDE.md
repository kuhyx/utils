# wcag (Dart)

Checks the pages of a website against WCAG 2.2 level AAA in a headless Chromium of its own. kuhy, 2027-01-01: every website, app and repo of his holds the highest grade, and every later change must too.

- `page/audit.js`: what axe cannot measure: `target` (44 px), `focus`, `edge` (3:1), `reflow` (320 px), `spacing`, `prose`. `page/axe.min.js` is axe-core as released (MPL-2.0, notice in its first lines); take a new one whole, never edit it.
- `lib/src/audit.dart`: the views: both themes, 1280 and 320 px. `settings.dart`: the `[wcag]` table of `repo-contract.toml`, with every key. `gate.dart`: builds in a copy, serves, reports.
- A Flutter page is a canvas: `expectWcagAaa` of `design_system` measures it in the app's widget tests.
- A part that kuhy ruled on carries `data-wcag-ok="target: the reason"`. It switches off one check for that part and what is in it. Never use it to get a commit through.

## Commands

- test: `dart test` (starts a real headless Chromium for some seconds)
- run: `../scripts/check_wcag.sh --repo PATH`, or `--dist FOLDER`, or `--url ADDRESS`

# The grade: WCAG 2.2, level AAA

Every website, app and repo of kuhy holds the highest grade of WCAG (2027-01-01).
Every new one does too, and so does every change.
Only `kaliszpsycholog-site` and `cleanup-plate` are left out, by his word.

## Who checks it

- At each commit, `scripts/check_repo_contract.sh` reads the files: no language, no alt text, a ring that is off, a target that is too small.
- At each commit to a website, `scripts/check_agent_ready.sh` opens every page in a real browser. It is this package.
- In each Flutter app, a widget test calls `expectWcagAaa(tester)` on its screens.
- Every night, the PC runs all of it in full and files a card for each fault.

## What to do

- Take the shared parts. They hold the grade: `design_system` 0.14.0, `web_ui` 0.15.0 or newer.
- Flutter: `import 'package:design_system/testing.dart';`, pump a screen, call `await expectWcagAaa(tester);`. Do it for each screen, and for an open dialog.
- Flutter: read a colour from the theme, `Theme.of(context).colorScheme` or `context.statusColors`. `AppPalette.accent` is the shade of the dark theme only.
- Website: say in `repo-contract.toml` where the pages are. `[agent_ready]` or `[site_app]` is enough; else write a `[wcag]` table.
- Website with its own server: `[wcag]` with `serve` and `url`, and made-up data.

## What it asks

| Rule | WCAG |
| --- | --- |
| Text is 7:1, large text 4.5:1 | 1.4.6 |
| Icons, edges of controls and the focus ring are 3:1 | 1.4.11 |
| A target is 44 px or more | 2.5.5 |
| A key does what a tap does, and the ring shows where you are | 2.1.3, 2.4.13 |
| Each control has a spoken name | 4.1.2 |
| Nothing is cut off at 200% text or 320 px | 1.4.4, 1.4.10 |
| Text blocks: 80 characters at most, never justified, 1.5 line height | 1.4.8 |

## When a part is right as it is

A letter inside a logo does not grow with the text. Say so, with the reason:

- a line of code or CSS: `wcag-ok: the reason`, on it or above it
- a part of a page: `data-wcag-ok="target: the reason"` (the name of the check first)
- a part of a Flutter screen: `expectWcagAaa(tester, except: {finder: 'the reason'})`

Never do it to get a commit through.

## What no tool can see

Film and sound need captions, a text and sign language. Hard words need a plain
version. A page needs a clear title, and help in the same place. Look at these by hand.
