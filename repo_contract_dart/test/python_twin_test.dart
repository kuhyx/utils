/// Compares the parser with Python's own `ast`.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/python/node.dart';
import 'package:repo_contract/src/python/parser.dart';
import 'package:test/test.dart';

import 'python_samples.dart';
import 'twin.dart';

/// Prints a hash of each tree, or the tree itself when there is one input.
const String _driver = '''
import ast, hashlib, json, sys, warnings
warnings.simplefilter("ignore")
sys.setrecursionlimit(20000)
def dump(n, piece=False):
    kind = type(n).__name__
    kids = [k for k in ast.iter_child_nodes(n) if not isinstance(k,
        (ast.expr_context, ast.operator, ast.unaryop, ast.boolop, ast.cmpop, ast.alias))]
    line = n.lineno if isinstance(n, (ast.expr, ast.stmt)) and not piece else 0
    more = ""
    if isinstance(n, ast.Constant):
        v = n.value
        more = ("str " + ascii(v) if isinstance(v, str) else "bytes" if isinstance(v, bytes)
            else "int" if isinstance(v, int) else "other")
    elif isinstance(n, ast.Name): more = n.id
    elif isinstance(n, ast.Attribute): more = n.attr
    elif isinstance(n, ast.keyword): more = n.arg or ""
    elif isinstance(n, ast.BinOp): more = type(n.op).__name__
    elif isinstance(n, ast.Dict): more = "".join("1" if k else "0" for k in n.keys)
    inner = isinstance(n, (ast.JoinedStr, ast.TemplateStr))
    return f"({kind} {line} {more}{''.join(dump(k, inner) for k in kids)})"
def tree(src):
    try: return dump(ast.parse(src))
    except (SyntaxError, ValueError): return "none"
given = json.load(sys.stdin)
for src in given["texts"]: print(json.dumps(tree(src)))
for name in given["files"]:
    try:
        text = open(name, encoding="utf-8").read()
    except (OSError, UnicodeDecodeError): text = ""
    print(json.dumps(hashlib.md5(tree(text).encode()).hexdigest() if not given["full"] else tree(text)))
''';

const Map<String, String> _operators = {
  '+': 'Add', '-': 'Sub', '*': 'Mult', '/': 'Div', '//': 'FloorDiv', //
  '%': 'Mod', '@': 'MatMult', '**': 'Pow', '<<': 'LShift', '>>': 'RShift',
  '|': 'BitOr', '&': 'BitAnd', '^': 'BitXor',
};
const Set<String> _noLine = {
  'Module', 'keyword', 'arg', 'arguments', 'withitem', 'comprehension', //
  'ExceptHandler', 'match_case', 'TypeVar', 'TypeVarTuple', 'ParamSpec',
};

/// Python's `ascii`.
String _ascii(String text) {
  final quote = text.contains("'") && !text.contains('"') ? '"' : "'";
  final out = StringBuffer(quote);
  for (final rune in text.runes) {
    out.write(switch (rune) {
      0x5c => r'\\',
      0x0a => r'\n',
      0x0d => r'\r',
      0x09 => r'\t',
      0x27 when quote == "'" => r"\'",
      < 32 ||
      (>= 127 && < 256) => '\\x${rune.toRadixString(16).padLeft(2, '0')}',
      > 0xffff => '\\U${rune.toRadixString(16).padLeft(8, '0')}',
      >= 256 => '\\u${rune.toRadixString(16).padLeft(4, '0')}',
      _ => String.fromCharCode(rune),
    });
  }
  return '$out$quote';
}

String _dump(PyNode node, {bool piece = false}) {
  final line =
      piece ||
          node.kind.startsWith('Match') && node.kind != 'Match' ||
          _noLine.contains(node.kind)
      ? 0
      : node.line;
  final more = switch (node.kind) {
    'Constant' when node.text != null => 'str ${_ascii(node.text!)}',
    'BinOp' => _operators[node.name]!,
    'Dict' => [for (final key in node.keys) key == null ? '0' : '1'].join(),
    _ => node.name,
  };
  final inner = node.kind == 'JoinedStr' || node.kind == 'TemplateStr';
  final kids = [for (final kid in node.children) _dump(kid, piece: inner)];
  return '(${node.kind} $line $more${kids.join()})';
}

String _tree(String source) {
  try {
    return _dump(parsePython(source));
  } on PySyntaxError {
    return 'none';
  }
}

/// A character by its name, which the parser cannot look up, and half of one,
/// which Dart joins to its other half.
final RegExp _differs = RegExp(r'\\N\{|\\u[dD][89abAB]');

void main() {
  test('small pieces of code give the same tree', () async {
    final random = seeded();
    final input = [
      ...pythonSamples,
      for (var i = 0; i < cases(20000); i++)
        mutated(random, pythonSamples, extra: ['\n', '"', ',', '(', ')', '*']),
    ];
    final theirs = await python(_driver, {
      'texts': input,
      'files': <String>[],
      'full': true,
    });
    var (wrong, trees) = (0, 0);
    for (final (i, source) in input.indexed) {
      final mine = _tree(source);
      if (mine != 'none') trees++;
      if (mine != theirs[i] && wrong++ < 25) {
        printOnFailure(
          '${_ascii(source)}\n  mine   $mine\n  theirs ${theirs[i]}',
        );
      }
    }
    expect(wrong, 0);
    expect(trees, greaterThan(input.length ~/ 10));
  });

  test('real files give the same tree', () async {
    final files = [
      for (final folder in [
        '..',
        ...?Platform.environment['PY_FILES']?.split(':'),
      ])
        for (final entry in Directory(folder).listSync(recursive: true))
          if (entry is File &&
              entry.path.endsWith('.py') &&
              !_differs.hasMatch(pythonReadText(entry.path) ?? ''))
            entry.path,
    ];
    final theirs = await python(_driver, {
      'texts': <String>[],
      'files': files,
      'full': false,
    });
    final wrong = [
      for (final (i, file) in files.indexed)
        if ('${md5.convert(utf8.encode(_tree(pythonReadText(file) ?? '')))}' !=
            theirs[i])
          file,
    ];
    expect(files.length, greaterThan(200));
    expect(wrong, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 30)));
}
