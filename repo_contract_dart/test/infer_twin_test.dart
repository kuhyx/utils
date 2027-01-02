/// Runs the Python twin on the same random repos and settings, for as long as
/// it exists.
@TestOn('linux')
library;

import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/calendar_app.dart';
import 'package:repo_contract/src/godot_feedback.dart';
import 'package:repo_contract/src/infer.dart';
import 'package:repo_contract/src/repo_config.dart';
import 'package:repo_contract/src/site_app.dart';
import 'package:repo_contract/src/stacks.dart';
import 'package:repo_contract/src/web.dart';
import 'package:test/test.dart';

import 'twin.dart';

const String _driver = '''
import json, sys
from pathlib import Path
from repo_contract import calendar_app, godot_feedback, infer, site_app, stacks, web
from repo_contract.launcher import ConfigError
for name, command in json.load(sys.stdin):
    repo = Path(name)
    p = infer.propose(repo, stacks.detect_stacks(repo))
    try:
        found = web.detect(repo)
        found = found and [web.render(found), web.hook_files(found)]
    except web.ConfigError as error:
        found = str(error)
    try:
        loaded = web.load(repo)
        loaded = loaded and [web.render(loaded), web.hook_files(loaded)]
    except web.ConfigError as error:
        loaded = str(error)
    try:
        calendar = calendar_app.problems(repo)
    except ConfigError as error:
        calendar = str(error)
    try:
        godot = godot_feedback.problems(repo)
    except ConfigError as error:
        godot = str(error)
    print(json.dumps([p.stack, p.lines(), p.notes, infer.quiet(command), found,
      loaded, web.problems(repo), site_app.problems(repo, public=True),
      site_app.problems(repo, public=False), calendar, godot]))
''';

const _app =
    '[site_app]\nname = "todo"\ntitle = "Todo"\nsummary = "Notes."\n'
    'kind = "tool"\nbuild = "scripts/build.sh x"\ndist = "build/site"\n';
const _android = '[site_app.android]\nlabel = "Todo"\nicon = "a/b"\n';
const List<String> _tables = [
  _app, '$_app$_android', '${_app}phone_only = true\n$_android', //
  '${_app}limits = "No sync."\nallow = ["text"]\n',
  '[site_app]\nskip = "a library, nothing to open"\n',
  '[site_app]\nskip = "short"\n', 'site_app = 3\n',
  '[agent_ready]\ndist = "./out/"\nbuild = "pnpm build"\nact = true\n',
  '[agent_ready]\nurl = "https://x.example"\nfiles = "^src/"\n',
  '[agent_ready]\nskip = "behind auth"\n', 'agent_ready = 1\n',
  '[agent_ready]\ndist = "../x"\ninstall = "npm ci"\n',
  '[calendar]\nskip = "why"\n',
  '[calendar]\n',
  '[godot_feedback]\nskip = "why"\n', //
  '[launcher]\nskip = "x"\n',
];
const _doc =
    'Run `python3 main.py`, `pytest -v tests` or `flutter test -vv x`; '
    '`ruff check .` `./gradlew test --verbose` `cargo test`.\n';
const _pubspec = 'name: x\ndependencies:\n  flutter:\n    sdk: flutter\n';

const Map<String, List<String>> _files = {
  'pubspec.yaml': [_pubspec],
  'web/x': [''],
  'app/pubspec.yaml': [_pubspec],
  'app/linux/x': [''],
  'project.godot': [''],
  'game/project.godot': [''],
  'src/a.gd': ['load("res://addons/dev_tools/dev_tools.gd")', ''],
  'addons/gut/gut_cmdln.gd': [''],
  'addons/gdUnit4/x': [''],
  'build.gradle': [''],
  'pyproject.toml': [''],
  'main.py': [''],
  'app.py': [''],
  'go.mod': [''],
  'main.go': [''],
  'Cargo.toml': [''],
  'src/main.rs': [''],
  'uv.lock': [''],
  'poetry.lock': [''],
  'pnpm-lock.yaml': [''],
  'yarn.lock': [''],
  'package-lock.json': [''],
  'package.json': [
    '{"scripts": {"build": "vite build", "dev": "vite", "test": "vitest"}}', //
    '{"scripts": {"build": "x"}}',
  ],
  'vite.config.ts': ["export default { build: { outDir: './out' } }", 'x'],
  'astro.config.mjs': ['outDir : "/abs"', 'outDir: "site/"'],
  'index.html': [''],
  'Makefile': ['test:\n\tx\nrun: y\n', 'check:\nstart:\n'],
  'run.sh': [''],
  'scripts/test.sh': [''],
  'scripts/build.sh': [''],
  'scripts/check_agent_ready.sh': [''],
  '.pre-commit-config.yaml': ['- id: agent-ready\n', ''],
  'CLAUDE.md': [_doc, ''],
  '.github/workflows/a.yml': ['  - run: pytest --verbose\n'],
  'tests/x': [''],
  'lib/a.dart': [
    'calendar.google.com/calendar/u/0/render', 'xCalendarContract', //
    "'calendar.google.com', '/calendar/r/eventedit'", 'a CalendarContract.x',
  ],
  'lib/test/b.dart': ['add_2_calendar'],
  'x/pubspec.yaml': ['  add_2_calendar: 1', '  device_calendar_plus: 2'],
  'a.txt': ['add_2_calendar'],
};

void main() {
  test('random repos are read alike', () async {
    final random = seeded();
    final repos = randomRepos(
      random,
      scratch(),
      cases(400),
      _files,
      chance: .2,
    );
    final commands = [
      for (final repo in repos)
        () {
          Process.runSync('git', ['init', '-q', repo.text]);
          if (random.nextInt(5) > 0) {
            // Few changes, as nearly any makes the file wrong at once.
            final text = [
              for (var n = random.nextInt(2); n >= 0; n--)
                mutated(
                  random,
                  _tables,
                  extra: ['"', '=', '3', 'true'],
                  most: 1,
                ),
            ].join('\n');
            put(repo.text, 'repo-contract.toml', text);
          }
          Process.runSync('git', ['-C', repo.text, 'add', '-A']);
          return mutated(random, [
            'pytest -v x --verbose', 'flutter test --reporter=expanded -vv', //
            'flutter test -r x', 'pytest -qq pytest', 'go test -v ./...',
          ]);
        }(),
    ];
    final theirs = await python(_driver, [
      for (final (i, repo) in repos.indexed) [repo.text, commands[i]],
    ]);
    Object? orError(Object? Function() work) {
      try {
        return work();
      } on ConfigError catch (error) {
        return error.message;
      }
    }

    List<String>? shown(AgentReady? found) =>
        found == null ? null : [found.render(), found.hookFiles];
    // The words of the TOML and pattern readers differ.
    final reader = RegExp(
      '(?<=not valid TOML: |unreadable repo-contract.toml: |valid regex: ).*',
      dotAll: true,
    );
    Object? rough(Object? value) => switch (value) {
      final String text => text.replaceFirst(reader, ''),
      final List<Object?> items => [for (final item in items) rough(item)],
      _ => value,
    };
    for (final (i, repo) in repos.indexed) {
      final proposal = propose(repo, detectStacks(repo));
      final mine = [
        proposal.stack, proposal.lines, proposal.notes, quiet(commands[i]), //
        orError(() => shown(detectAgentReady(repo))),
        orError(() => shown(loadAgentReady(repo))),
        agentReadyProblems(repo), siteAppProblems(repo, public: true),
        siteAppProblems(repo, public: false),
        orError(() => calendarProblems(repo)),
        orError(() => godotFeedbackProblems(repo)),
      ];
      final other = theirs[i]! as List;
      for (final (part, value) in mine.indexed) {
        expect(
          rough(plain(value)),
          rough(other[part]),
          reason:
              'part $part of ${repo.text}\n'
              '${readConfigText(repo)}\n${commands[i]}',
        );
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}

String readConfigText(PythonPath repo) =>
    pythonReadText((repo / configName).text) ?? 'no settings';
