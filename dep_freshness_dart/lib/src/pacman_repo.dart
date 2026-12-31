import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dep_freshness/src/net.dart';
import 'package:python_compat/python_compat.dart';

const int _block = 512;
const Map<String, List<int>> _packed = {
  'zstd': [0x28, 0xb5, 0x2f, 0xfd],
  'xz': [0xfd, 0x37, 0x7a, 0x58, 0x5a],
  'bzip2': [0x42, 0x5a, 0x68],
};

/// `<version> <sha256>` of a package in an Arch-style repo, or null.
///
/// [name] is `<url of the .db>#<package>`. A repo has one version of each
/// package, so that one is the newest.
Future<String?> pacmanLatest(Net net, String name) async {
  final at = name.lastIndexOf('#');
  final (repo, package) = (
    name.substring(0, at < 0 ? 0 : at),
    name.substring(at + 1),
  );
  final body = await net.bytes(repo);
  if (body == null) return null;
  final tar = await _unpack(repo, Uint8List.fromList(body));
  if (tar.length < _block || !_isHeader(tar)) {
    // The login page of a hotel network is no answer.
    throw Offline('$repo: not a repo db');
  }
  for (final (path, content) in _files(tar)) {
    // `foo-` is also the start of `foo-git-1.0-1/`: %NAME% decides.
    if (!path.startsWith('$package-') || !path.endsWith('/desc')) continue;
    final fields = _fields(utf8.decode(content, allowMalformed: true));
    final version = fields['VERSION'] ?? '';
    if (fields['NAME'] == package && version.isNotEmpty) {
      return pythonStrip('$version ${fields['SHA256SUM'] ?? ''}');
    }
  }
  return null;
}

bool _startsWith(List<int> body, List<int> magic) =>
    body.length >= magic.length &&
    Iterable<int>.generate(magic.length).every((i) => body[i] == magic[i]);

Future<Uint8List> _unpack(String url, Uint8List body) async {
  try {
    if (_startsWith(body, const [0x1f, 0x8b])) {
      return Uint8List.fromList(gzip.decode(body));
    }
    for (final MapEntry(key: tool, value: magic) in _packed.entries) {
      if (!_startsWith(body, magic)) continue;
      final run = await Process.start(tool, ['-dc']);
      run.stdin.add(body);
      final closed = run.stdin.close().catchError((Object _) {});
      final errors = run.stderr.drain<void>();
      final out = BytesBuilder(copy: false);
      await run.stdout.forEach(out.add);
      await (closed, errors).wait;
      if (await run.exitCode != 0) throw Offline('$url: $tool cannot read it');
      return out.takeBytes();
    }
  } on ProcessException catch (error) {
    throw Offline('$url: needs ${error.executable}: ${error.message}');
  } on FormatException catch (error) {
    throw Offline('$url: not a repo db (${error.message})');
  }
  return body;
}

/// The checksum of a header: its bytes, with spaces for the checksum itself.
bool _isHeader(Uint8List header) {
  var sum = 8 * 0x20;
  for (var i = 0; i < _block; i++) {
    if (i < 148 || i >= 156) sum += header[i];
  }
  return _octal(header, 148, 8) == sum;
}

String _text(Uint8List bytes, int from, int length) {
  final field = bytes.sublist(from, from + length);
  final end = field.indexOf(0);
  return utf8.decode(
    end < 0 ? field : field.sublist(0, end),
    allowMalformed: true,
  );
}

int _octal(Uint8List bytes, int from, int length) =>
    int.tryParse(_text(bytes, from, length).trim(), radix: 8) ?? 0;

/// The plain files of a tar, with long names in the GNU and the pax form.
Iterable<(String, Uint8List)> _files(Uint8List tar) sync* {
  String? long;
  for (var at = 0; at + _block <= tar.length;) {
    final header = Uint8List.sublistView(tar, at, at + _block);
    if (!_isHeader(header)) return;
    final size = _octal(header, 124, 12);
    final (start, end) = (at + _block, at + _block + size);
    if (end > tar.length) return;
    final content = Uint8List.sublistView(tar, start, end);
    at = start + (size + _block - 1) ~/ _block * _block;
    final kind = String.fromCharCode(header[156]);
    if (kind == 'L') {
      long = _text(content, 0, size);
      continue;
    }
    if (kind == 'x') {
      long = RegExp(
        r'^\d+ path=(.*)$',
        multiLine: true,
      ).firstMatch(utf8.decode(content, allowMalformed: true))?[1];
      continue;
    }
    if (kind == 'g') continue;
    final prefix = _text(header, 257, 6) == 'ustar'
        ? _text(header, 345, 155)
        : '';
    final short = _text(header, 0, 100);
    final name = long ?? (prefix.isEmpty ? short : '$prefix/$short');
    long = null;
    if (kind == '0' || kind == '\x00' || kind == '7') yield (name, content);
  }
}

/// The first line under each `%KEY%`.
Map<String, String> _fields(String desc) {
  final lines = pythonSplitLines(desc);
  final fields = <String, String>{};
  for (var i = 0; i + 1 < lines.length; i++) {
    final line = lines[i];
    if (line.length > 2 && line.startsWith('%') && line.endsWith('%')) {
      final key = line.replaceAll(RegExp(r'^%+|%+$'), '');
      fields.putIfAbsent(key, () => pythonStrip(lines[i + 1]));
    }
  }
  return fields;
}
