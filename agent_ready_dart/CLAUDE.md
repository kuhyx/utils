# agent_ready (Dart)

Dart twin of the Python gate `../agent_ready`: checks a build folder or a live site against AgentReady. `../agent_ready/check.sh` runs this one, compiled by `scripts/dart_gate.sh`; `UTILS_GATE=python` runs the Python one, and so does a machine without dart. What each `AR-*` item means: `../agent_ready/README.md` and its `DOCS-spec-notes.md`.

- `lib/src/check.dart`: arguments and exit codes. `site.dart`: a folder or a live site behind one interface. `context.dart`: the pages, read once. `checks_find.dart`, `checks_read.dart`, `checks_act.dart`: the items. `formats.dart`: robots, sitemap, llms.txt, catalog. `scan.dart`: what an agent without JavaScript sees in a page.
- Different from Python on purpose:
  - Broken HTML (a second `<head>`, a `</div>` inside a `<pre>`) is read as a browser reads it. Python loses or keeps other text there. The random test therefore keeps its HTML edits whole.
  - A link with a bad host, a path that is not ASCII, or XML of an unknown encoding gets an answer. Python crashes.
  - Errors of the network and of the XML parser have other words.
- `package:html` knows no `<template>` and reads `<noscript>` as text, so `scan.dart` renames both tags before it parses.
- `package:xml` accepts more than Python's expat. `_refuseLoose` in `formats.dart` refuses the rest.
- Change a check? Change it in both, until the Python one is deleted.

## Commands

- test: `dart test` (`test/python_twin_test.dart` also runs the Python twin on 3000 random folders and 200 random live sites; `SEED=n` gives other folders)
