# repo_contract (Dart)

Dart twin of the Python gate `../repo_contract`; the rules are in its `README.md`. `scripts/check_repo_contract.sh`, `check_agent_ready.sh` and `install_repo_contract_gate.sh` run this one, compiled by `scripts/dart_gate.sh`; `UTILS_GATE=python` runs the Python one, and so does a machine without dart. `sweep`, `hook_sync`, `bootstrap` and `one_word` run as `scripts/dart_gate.sh repo_contract_dart <name>`.

- `lib/src/check.dart`: every rule on one repo, and the exit codes. `contract.dart`: the Commands section. `no_actions.dart`, `visibility.dart`, `order.dart`: small rules. `repo_config.dart`: `repo-contract.toml`. `cli.dart`: arguments.
- `launcher.dart`, `launcher_label.dart`, `label_widths.dart`, `png_ink.dart`, `android_manifest.dart`, `gradle_blocks.dart`, `xml_strict.dart`, `xml_tree.dart`: name, icon and widget of an app.
- `component_*.dart`, `looks.dart`, `calendar_app.dart`, `site_app.dart`: the looks an app may not have.
- `one_word*.dart`, `sources.dart`, `text_split.dart`: the one-word rule. `python/` is a parser of Python with the trees of `ast`, for texts in Python apps.
- `infer.dart`, `stacks.dart`, `bootstrap.dart`, `install.dart`, `precommit.dart`, `hook_sync.dart`, `sweep.dart`: put the gate into a repo and keep it fresh.
- `web.dart`, `agent_ready_gate.dart`, `isolate.dart`: the AgentReady gate. It builds in a copy, never in the repo.
- The compiled program lives in `~/.cache`, so the launchers say where utils is: `REPO_CONTRACT_UTILS`, else `~/src/utils`.
- `one_word_code.dart` walks whole files: give a regex that ends in `$` only the tail it can match, or one commit takes seconds.
- Still Python: `one_word.py`, `one_word_hook.py` and `launcher_label.py`, which `~/.claude/hooks` and the settings run, and what `site_app` imports.
- Different from Python on purpose:
  - Where Python ends in a traceback (odd indent of a hook, no local block, `CLAUDE.md` and `AGENTS.md` that are both dead links, an absolute `outDir`, a broken `IHDR`), this one says why and exits 1.
  - The words of the TOML, XML, zlib and regex errors.
  - `\N{NAME}` in a Python text becomes U+FFFD: Dart has no table of names.
- Change a rule? Change it in both, until the Python one is deleted.

## Commands

- test: `dart test` (the `*_twin_test.dart` also run the Python twin on random repos; `SEED=n` gives other ones)
