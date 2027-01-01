/// What the tests of this package share.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/site_app.dart';
import 'package:site_app/src/files.dart';

/// Random builds, the same for a seed.
class Fuzz {
  Fuzz(int seed) : random = Random(seed);

  final Random random;

  T pick<T>(List<T> from) => from[random.nextInt(from.length)];

  bool chance(int percent) => random.nextInt(100) < percent;

  String many(List<String> parts, int most) =>
      [for (var i = random.nextInt(most + 1); i > 0; i--) pick(parts)].join();

  String page(String name) => [
    if (chance(70)) '<!doctype html>\n<html lang="pl">',
    if (chance(96)) pick(['<head>', "<HEAD class='a'>", '<head\n>']),
    many([
      '<title>żółw 😀</title>\r\n',
      '<meta charset="utf-8">',
      '<base href="/apps/$name/">',
      '<link rel="stylesheet" href="a.css">',
      '<link rel=stylesheet href=/apps/$name/a.css media="print">',
      '<link rel="stylesheet" href="sub/b.css">',
      '<link rel="stylesheet" href="none.css">',
      '<link rel="shortcut icon" href="i.svg">',
      '<link rel="modulepreload" href="m.js">',
      '<script src="a.js"></script>',
      '<script src="a.js" async></script>',
      '<script src="a.js" defer></script>',
      '<script type="module" src="m.js"></script>',
      '<script type="module" crossorigin src="./m2.js"></script>',
      '<script src="https://x.org/a.js"></script>',
      '<script>let a = "</scr" + "ipt>";</script>\n',
    ], 7),
    if (chance(90)) '</head><body>',
    many([
      '<p>tekst</p>\n',
      '<img src="i.svg" alt="">',
      '<img class="a" src="sub/j.svg">',
      '<img src="k.png">',
      '<script src="a.js"></script>',
      '<script src="big.js"></script>',
      '<script>loadPackage("numpy")</script>',
      '<script src="/apps/shared/pyodide/pyodide.js"></script>',
    ], 6),
    if (chance(80)) '</body></html>\n',
  ].join();

  String code() => many([
    'console.log("żółw");\n',
    'const s = "</script><!--";\n',
    'function f(a) { return a + 1; }\nf(2);\n',
    'loadPackage(["numpy", \'micropip\']);\n',
    'const p = "/apps/shared/pyodide/pyodide.mjs";\n',
    if (chance(15)) 'loadPackage("nothing");\n',
    if (chance(8)) 'fetch("http://192.168.1.43:8765");\n',
    if (chance(8)) '// /home/kuhy/x\n',
    if (chance(8)) 'ghp_${'a' * 36}\n',
    if (chance(8)) 'import(',
  ], 5);

  String style() => many([
    'body { color: red; }\n',
    '.ż { background: url("i.svg"); }\n',
    '.a { background: url(../k.png) }\n',
    '@import "a.css";\n',
    'p::after { content: "</style>"; }\n',
  ], 4);

  /// Fills [dist] with a random build.
  void build(PythonPath dist, String name) {
    void put(String path, String text) {
      File('${dist.text}/$path')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);
    }

    Directory(dist.text).createSync(recursive: true);
    if (chance(97)) put('index.html', page(name));
    if (chance(30)) put('sub/page.html', page(name));
    for (final path in ['a.js', 'm.js', 'm2.js']) {
      if (chance(85)) put(path, code());
    }
    for (final path in ['a.css', 'sub/b.css']) {
      if (chance(85)) put(path, style());
    }
    for (final path in ['i.svg', 'sub/j.svg']) {
      if (chance(85)) put(path, '<svg xmlns="a"><path d="M0 0"/></svg>\n');
    }
    if (chance(60)) {
      put(
        'big.js',
        [
          for (var i = 0; i < 3000; i++) 'x(${random.nextInt(1 << 30)});',
        ].join('\n'),
      );
    }
    if (chance(5)) put('a.js.map', '{}');
    if (chance(5)) Link('${dist.text}/link').createSync('a.js');
  }
}

/// Each file below [root] with its bytes as text.
Map<String, String> treeOf(PythonPath root) => {
  for (final path in below(root))
    if (isFile(path))
      path.relativeTo(root)!.text: latin1.decode(
        File(path.text).readAsBytesSync(),
      ),
};

SiteApp appOf(
  String name, {
  String build = 'true',
  String? label,
  List<String> allow = const [],
}) => (
  name: name,
  title: 'T',
  summary: 'S',
  kind: 'tool',
  build: build,
  dist: 'dist',
  limits: '',
  allow: allow,
  phoneOnly: false,
  android: label == null ? null : (label: label, icon: 'icon'),
);

/// Puts a small stand-in for Pyodide into [shared].
void putPyodide(PythonPath shared) {
  final home = Directory('${shared.text}/pyodide')..createSync(recursive: true);
  void put(String name, String text) =>
      File('${home.path}/$name').writeAsStringSync(text);
  for (final name in [
    'pyodide.js', 'pyodide.js.br', 'pyodide.mjs', 'pyodide.asm.wasm', //
    'python_stdlib.zip', 'numpy.whl', 'micropip.whl', 'packaging.whl',
  ]) {
    put(name, name);
  }
  Map<String, Object?> entry(String name, [List<String> needs = const []]) => {
    'file_name': '$name.whl',
    'depends': needs,
  };
  put(
    'pyodide-lock.json',
    jsonEncode({
      'packages': {
        'numpy': entry('numpy'),
        'micropip': entry('micropip', ['packaging']),
        'packaging': entry('packaging'),
      },
    }),
  );
}
