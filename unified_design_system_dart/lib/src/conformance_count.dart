import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';

const Set<String> _suffixes = {'.dart', '.css', '.ts', '.tsx', '.astro'};
const Set<String> _skipped = {
  '.git',
  'node_modules',
  'build',
  'dist',
  '.dart_tool',
  '.astro',
  '.next',
  'coverage',
  'generated',
  '__pycache__',
  '.venv',
  'test',
  'tests',
  '__tests__',
  '.fvm',
  '.pub-cache',
};
final RegExp _madeOrTest = pythonRegExp(
  r'(\.g\.dart|\.freezed\.dart|\.d\.ts|\.test\.[jt]sx?|_test\.dart)$',
);
final RegExp _tokenFile = pythonRegExp(
  r'^_?(tokens?|theme|palette|colou?rs?)\b',
  ignoreCase: true,
);

/// A larger file was not written by hand.
const int maxBytes = 1000000;

final RegExp _block = pythonRegExp(r'/\*.*?\*/', dotAll: true);
final RegExp _line = pythonRegExp(r'(?<![:\w])//.*');
final RegExp _definition = pythonRegExp(r'--[\w-]+\s*:[^;}]*;?');
final RegExp _media = pythonRegExp(r'@(media|container)\b');
final RegExp _hex = pythonRegExp(
  '#(?:[0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{3,4})'
  r'\b|\b0x[0-9A-Fa-f]{8}\b',
);
final RegExp _unit = pythonRegExp(
  r'(?<![\w.#-])(?!0+(?:\.0+)?(?:px|pt)\b)\d+(?:\.\d+)?(?:px|pt)\b',
);
final RegExp _use = pythonRegExp(
  r'var\(--|\bApp(?:Palette|Spacing|Radius|TextSize|Duration|Curve)\.\w+'
  r'|\bTheme\.of\(|\bcolorScheme\.|\btextTheme\.',
);

/// What is counted in one surface: an app, a package or the whole repo.
class Surface {
  /// Creates it.
  const Surface(this.name, {this.files = 0, this.tokens = 0, this.raw = 0});

  /// Its folder, from the repo.
  final String name;

  /// How many files it has.
  final int files;

  /// How often a token is used.
  final int tokens;

  /// How often a colour or a size is written out.
  final int raw;

  /// How many of 100 values are tokens; null if there is no value.
  double? get conformance {
    final all = tokens + raw;
    return all == 0 ? null : roundedToTenth(100.0 * tokens / all);
  }

  /// Both together, with the name of this one.
  Surface operator +(Surface other) => Surface(
    name,
    files: files + other.files,
    tokens: tokens + other.tokens,
    raw: raw + other.raw,
  );

  /// As the report has it.
  Map<String, Object?> get json => {
    'name': name,
    'files': files,
    'token_usages': tokens,
    'raw_literals': raw,
    'conformance': conformance,
  };
}

/// Python's `round(value, 1)`.
double roundedToTenth(double value) =>
    value.isFinite ? double.parse(pythonFixed(value, 1)) : value;

/// The tokens and the written out values of one file.
({int tokens, int raw}) countText(String text, String suffix) {
  var plain = text.replaceAll(_block, '');
  if (suffix != '.css') plain = plain.replaceAll(_line, '');
  var (tokens, raw) = (0, 0);
  for (final line in pythonSplitLines(plain)) {
    tokens += _use.allMatches(line).length;
    if (_media.hasMatch(line)) continue;
    final rest = line.replaceAll(_definition, '');
    raw += _hex.allMatches(rest).length + _unit.allMatches(rest).length;
  }
  return (tokens: tokens, raw: raw);
}

/// Every surface of [repo], by name.
List<Surface> scan(PythonPath repo) {
  final found = <String, Surface>{};
  final roots = <String, bool>{};
  for (final path in _uiFiles(repo.text)) {
    var root = path.parent;
    while (root.text != repo.text &&
        !roots.putIfAbsent(root.text, () => _hasManifest(root.text))) {
      root = root.parent;
    }
    final name = root.relativeTo(repo)!.text;
    final text = utf8.decode(
      File(path.text).readAsBytesSync(),
      allowMalformed: true,
    );
    final (:tokens, :raw) = countText(
      text.replaceAll(_newline, '\n'),
      path.suffix,
    );
    found[name] =
        (found[name] ?? Surface(name)) +
        Surface(name, files: 1, tokens: tokens, raw: raw);
  }
  return found.values.toList()
    ..sort((a, b) => compareByCodePoint(a.name, b.name));
}

final RegExp _newline = RegExp(r'\r\n?');

List<FileSystemEntity> _entries(String folder) {
  try {
    return Directory(folder).listSync(followLinks: false);
  } on FileSystemException {
    return const [];
  }
}

bool _hasManifest(String folder) =>
    ['pubspec.yaml', 'package.json'].any(
      (name) =>
          FileSystemEntity.typeSync('$folder/$name') !=
          FileSystemEntityType.notFound,
    ) ||
    _entries(
      folder,
    ).any((one) => PythonPath(one.path).name.startsWith('astro.config.'));

Iterable<PythonPath> _uiFiles(String folder) sync* {
  for (final entry in _entries(folder)) {
    final path = PythonPath(entry.path);
    if (entry is Directory) {
      if (!_skipped.contains(path.name)) yield* _uiFiles(entry.path);
      continue;
    }
    if (!_suffixes.contains(path.suffix) ||
        _madeOrTest.hasMatch(path.name) ||
        _tokenFile.hasMatch(path.stem)) {
      continue;
    }
    final stat = FileStat.statSync(entry.path);
    if (stat.type == FileSystemEntityType.file && stat.size <= maxBytes) {
      yield path;
    }
  }
}
