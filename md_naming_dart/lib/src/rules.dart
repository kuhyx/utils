import 'package:python_compat/python_compat.dart';

/// Folders of dependencies, build output and caches: never walked.
const Set<String> excludedDirs = {
  '.git', 'node_modules', '.dart_tool', 'build', '.venv', 'venv', 'env', //
  'site-packages', 'target', 'ephemeral', '__pycache__', '.mypy_cache',
  '.pytest_cache', '.ruff_cache', 'dist', '.next', 'vendor', 'third_party',
  'Pods', '.gradle', '.idea', '.cxx', 'coverage', 'htmlcov', '.tox',
  'Library', 'Temp', 'obj', '.terraform', '.fvm', '.angular', '.cache',
  '.svelte-kit', 'migrations', '.ci-mirror-venv', '.hippo', '.build-deps',
  '.utils',
};

/// Clones of the work of others, by the name of their folder. The dotfile ones
/// sit outside the project folders: a rename once hit 5 files in nvm and
/// ohmyzsh.
const Set<String> _thirdPartyRepos = {
  'llama_cpp_dart_local', 'aseprite-mcp', 'Mapperatorinator', 'aur', //
  'build-your-own-x', 'build_your_x', 'byox-ladder', 'warriorjs', 'untools',
  'awesome-mcp-explorer', 'runnerup', 'depotdownloader', 'actions-runner',
  '.nvm', '.oh-my-zsh', '.cargo', '.rustup', '.pyenv', '.fzf', '.tmux',
  'flax-editor', 'flax-mcp-test', 'diet-guard-peer-backup',
  'claude_refactor_staging',
};

/// Trees whose markdown some tool names or makes: GitHub, agent memory, skill
/// bundles, generated code.
const List<String> _exemptTrees = [
  '/.github/', '/.projectmem/', '/.hippo/', '/.agents/', '/.claude/', //
  '/ios/Runner/', '/android/app/src/', '/generated/',
];

/// Names that a tool, GitHub or a licence asks for, letter by letter.
const Set<String> _reservedNames = {
  'SKILL.md', 'CLAUDE.md', 'AGENTS.md', 'copilot-instructions.md', //
  'CONTRIBUTING.md', 'SECURITY.md', 'CODE_OF_CONDUCT.md', 'CHANGELOG.md',
  'NOTICE.md', 'CREDITS.md', 'ATTRIBUTION.md', 'THIRD_PARTY_NOTICES.md',
  'LICENSE.md', 'ISSUE_TEMPLATE.md', 'PULL_REQUEST_TEMPLATE.md',
  'BRANCH_PROTECTION.md',
};

/// A dated backup, as in `~/archive/2026-07-05-name`: matched by shape, since
/// a list of names went stale once.
final RegExp _datedBackup = RegExp(
  r'^\p{Nd}{4}-\p{Nd}{2}-\p{Nd}{2}-',
  unicode: true,
);

final RegExp _allowed = RegExp(r'^(README|CLAUDE.*|DOCS.*)\.(md|markdown)$');

/// What a person sees for a TODO file: the whole instruction, in one line.
const String todoBanned =
    'TODO*.md files are banned: add a task with the todo MCP add_task '
    '(or todo_note.dart --repo kuhyx/<name>)';

/// Whether [path] is markdown by its ending.
bool isMarkdown(PythonPath path) =>
    const {'.md', '.markdown'}.contains(path.suffix.toLowerCase());

/// Whether the rule leaves [full] alone. It takes the full path: a relative
/// one lacks the name of the repo, and the same file would pass one way and
/// fail the other.
bool isExempt(PythonPath full) {
  final folders = full.text.split('/');
  final name = folders.last;
  return folders.take(folders.length - 1).any(excludedDirs.contains) ||
      folders.any(
        (part) =>
            _thirdPartyRepos.contains(part) || _datedBackup.hasMatch(part),
      ) ||
      _exemptTrees.any(full.text.contains) ||
      _reservedNames.contains(name);
}

/// The rule that [path] breaks, or null.
String? violationOf(PythonPath path, {required PythonPath cwd}) {
  if (!isMarkdown(path) || isExempt(cwd / path.text)) return null;
  if (path.name.startsWith('TODO')) return todoBanned;
  if (_allowed.hasMatch(path.name)) return null;
  return 'name must start with README / CLAUDE / DOCS';
}
