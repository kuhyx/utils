import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/files.dart';

/// One problem per GitHub workflow file (kuhy, 2026-12-24).
///
/// Nothing may rest on the free minutes of GitHub, in public repos too. The
/// checks are git hooks, the full tests run each night on kuhy's PC
/// (todoImplementer, "The night run" in its DOCS-nolimit.md), and the app store
/// builds and ships the apps. Actions is also switched off on GitHub, so a
/// workflow would never run and only look like a safety net.
List<String> actionProblems(PythonPath repo) => workflowFiles(
  repo,
).map((path) => _problem(path.relativeTo(repo)!)).toList();

String _problem(PythonPath path) =>
    "${path.text}: delete it: kuhy's repos use no GitHub Actions. A check is a "
    "git hook, a full test run is the PC's night run (the `nightly:` bullet of "
    'CLAUDE.md)';
