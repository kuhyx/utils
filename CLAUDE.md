# utils

Monorepo of shared gates and libraries (app_errors, dep_freshness, file_length, md_naming,
repo_contract, coverage_gaps, devstats (`devstats/run.sh`: one-shot run + HTML report), crdt-sync, gatelock, freedays, sickdays, earned_time, music_theory, game_recording,
flutter_web_drive (headless Flutter-web E2E driver + MCP; runs `flutter_web_drive_dart`), relay_http_flutter (a phone app for a PC-only server, PC half `rtdb_relay/rtdb_relay/http_bridge.py`), ...).
`godot_dev_tools/` is a Godot addon (GDScript): `godot_dev_tools/test.sh` runs its GUT tests.
`kuhy_credit/` is the shared "Created by kuhy" credit, one implementation per stack (web, Flutter,
Godot, Tk, terminal, LaTeX) generated from `kuhy_credit/credit.json`; `kuhy_credit/README.md` lists each
stack's test and E2E command, `python -m generator.generate --check` (from `kuhy_credit/`) the drift check.
Python packages with a root-level `<pkg>/tests` run with `PYTHONPATH=.`;
subprojects with their own `pyproject.toml` run via `scripts/run_subproject_tests.sh <dir>`.
`scripts/check_repo_contract.sh` is the REAL shared gate (not a shim): never
overwrite it with `repo_contract/templates/check_repo_contract.shim.sh`.

## Commands

- run: n/a: collection of gates and libraries, no single entry point
- test: `PYTHONPATH=. python -m pytest -q -n 4 agent_ready/tests coverage_gaps/tests dart_twin/tests dep_freshness/tests devstats/tests file_length/tests flutter_web_drive/tests home_paths/tests md_naming/tests repo_contract/tests scripts/tests site_app/tests unified-design-system/tests`
- nightly: `scripts/test_all.sh`
- test-changed: `scripts/test_changed.sh`
- lint: n/a: dropped (kuhy, 2026-11-27)
- coverage: `PYTHONPATH=. python -m pytest -q -n 4 agent_ready/tests coverage_gaps/tests dart_twin/tests dep_freshness/tests devstats/tests file_length/tests flutter_web_drive/tests home_paths/tests md_naming/tests repo_contract/tests scripts/tests site_app/tests unified-design-system/tests --cov --cov-branch --cov-report=xml`
- coverage-gaps: `coverage-gaps coverage.xml`
- deploy: `git -C ~/src/utils pull --ff-only && ~/src/utils/scripts/deploy.sh` (installs the sickdays CLI + launcher from the live checkout, then exits 1 unless every released library's version tag is on origin and matches HEAD and the live `sickdays` runs the text-free checkout; `--verify-only` for the health check alone)

## Rules

- Security: every repo of kuhyx, present or future, is held to the OWASP Top 10:2025 at commit, push and release, and swept daily (kuhy, 2027-01-02: "make sure that ALL PREVIOUS AND FUTURE REPOS do NOT have those issue"). `owasp/CLAUDE.md`; test: `owasp/tests/test_owasp.sh`.
- Accessibility: every screen of every website and app, present or future, holds WCAG 2.2 level AAA after every change (kuhy, 2027-01-01). How, and who checks it: `wcag_dart/CLAUDE.md`, which is the page auditor.
- Search: no search in any app may ever show an empty list while there is something to search (kuhy, 2026-12-24). Use `fuzzy_search` (Dart) or `ts_core` (web), never a `contains` of your own; both read `fuzzy_search/test/cases.json`.
- Calendar: every app, present or future, that adds events hands them to kuhy's own calendar app and never to Google Calendar or Android's calendar store (kuhy, 2026-12-26: "ALL my existing AND future apps should use MY own calendar app to add events"). Use `calendar_handoff`; missing something there? Change the calendar app (`~/src/google-calendar-client`).
- Recorder: every Flutter app of his on his phone, present or future, depends on `app_recorder`, so it records itself for the activity tracker's suggestions (kuhy, 2027-01-02: "we should be able to track EVERYTHING that hapoens inside OUR OWN apps"). Not a messenger, mail or phone app, not Focuser. It needs the dependency and no code.
- Steps of 15 minutes: every app, present or future, that gives kuhy something to do makes it of steps, and no step takes more than 15 minutes, worst case (kuhy, 2026-12-29: "every single atomic task should be doable progressed further even on regular workdays"). A long task names its open steps: `HandedStep` in `calendar_handoff`, or the lines `- 10 min: what to do` in the notes from a script. Name them by what to do, never "part 1".
- Browser version: every repo that is public on GitHub works, as fully as it can, when deployed at `kuhy.duckdns.org/apps/<name>/`, with no backend and all data in the visitor's browser (kuhy, 2026-12-22). How: `site_app/CLAUDE.md`.
- Offline-first: every app that syncs or shares data, whatever the transport, saves each write locally first (readable at once) and keeps all pulled data, details included (`~/.claude/rules/offline-first.instructions.md`; audit `DOCS-offline-first.md`). The `crdt_sync_dart` contract is in its README ("Offline-first contract"), check `cd crdt_sync_dart && dart test test/offline_first_test.dart`.
