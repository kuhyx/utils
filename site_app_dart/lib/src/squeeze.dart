import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:python_compat/python_compat.dart';
import 'package:site_app/src/files.dart';
import 'package:site_app/src/tools.dart';

const Set<String> _kinds = {
  '.js', '.mjs', '.wasm', '.json', '.css', '.html', '.svg', '.pck', //
  '.data', '.ttf', '.otf', '.frag', '.bin',
};
const int _atLeast = 1024;
const int _small = 1 << 20;

/// Writes a `.br` and a `.gz` next to each file below [root] that they shrink;
/// Caddy sends those as they are.
Future<void> squeeze(PythonPath root) async {
  final files = [
    for (final path in below(root))
      if (_kinds.contains(path.suffix) && isFile(path)) path,
  ];
  var next = 0;
  Future<void> work() async {
    while (next < files.length) {
      await _squeezeOne(files[next++].text);
    }
  }

  await Future.wait([
    for (var n = Platform.numberOfProcessors; n > 0; n--) work(),
  ]);
}

Future<void> _squeezeOne(String path) async {
  final size = File(path).lengthSync();
  if (size < _atLeast || !await Isolate.run(() => _gzip(path))) return;
  // 11 saves a tenth, but takes seconds per megabyte.
  final quality = size < _small ? '11' : '9';
  final said = await ask('brotli', ['-q', quality, '-f', '-k', '--', path]);
  if (said.code != 0) throw Refused('brotli failed: ${said.errors}');
}

bool _gzip(String path) {
  final raw = File(path).readAsBytesSync();
  final packed = GZipCodec(level: 9).encode(raw);
  if (packed.length > raw.length * 0.95) return false;
  File('$path.gz').writeAsBytesSync(packed);
  return true;
}
