import 'dart:convert';
import 'dart:io';

/// The signs that `[[:space:]]` of grep and awk takes, for a class.
const String space = r' \t\n\v\f\r';

/// The lines of [file]; the end of the last line is no line of its own.
List<String> linesOf(String file) {
  final text = utf8.decode(File(file).readAsBytesSync(), allowMalformed: true);
  final lines = text.split('\n');
  if (lines.last.isEmpty) lines.removeLast();
  return lines;
}
