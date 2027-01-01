# dep_freshness (Dart)

Dart twin of the Python gate `../dep_freshness`: fails when a dependency is not pinned to one exact version, or is behind its newest stable release. `scripts/check_dependency_freshness.sh`, `dep_freshness_changed.sh` and `install_dependency_freshness_gate.sh` run this one, compiled by `scripts/dart_gate.sh`; `UTILS_GATE=python` runs the Python one, and so does a machine without dart.

- `lib/src/check.dart`: arguments and exit codes. `changed.dart`: `--changed`, only what the branch changed. `discover.dart`: which files are manifests. `parse_small.dart`, `parse_config.dart`, `lines.dart`: their readers. `git_sources.dart`: pins of a git tag.
- `versions.dart`, `pep440.dart`, `vercmp.dart`, `constraints.dart`: which version is newer, and what a range allows.
- `registries.dart`, `pacman_repo.dart`: the newest version of each ecosystem. All of it goes through `net.dart`: one probe per host, three tries, a budget of 4 s without `--strict`. `resolve.dart`: eight at a time, cache first. `cache.dart`: the file that both versions share.
- `evaluate.dart`: the verdict. `allowlist.dart`, `excuse.dart`: the exceptions. `report.dart`: the text and the JSON. `installer.dart`: puts the gate into a repo.
- The compiled program lives in `~/.cache`, so the launchers tell it where things are: `DEP_FRESHNESS_SHARED_ALLOWLIST` and `DEP_FRESHNESS_TEMPLATES`. Without the first there is no shared allowlist.
- Different from Python on purpose:
  - A YAML key given twice makes the file unreadable, as in pub. Python takes the last one.
  - An odd answer of a registry counts as offline. Python crashes.
  - YAML errors have other words, and so has a line end that only YAML knows (U+2028).
  - A git address with letters that are not ASCII.
- Python lists failed lookups in random order, so the twin test sorts them.
- Change a rule? Change it in both, until the Python one is deleted.

## Commands

- test: `dart test` (cold about 26 s; before the tests were compiled and ran side by side, 79 s; `test/python_twin_test.dart` also runs the Python twin on random repos; `SEED=n` gives other ones, `TWIN_CASES=n` more of them)
