import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';

final RegExp _isoDay = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}\n?$');
const int _maxBytes = 64;

/// The one day written in the switch file at [path], else [parked].
///
/// Read afresh each time. A link, a pipe, a missing file and any other text
/// all give [parked]; it never throws.
Day switchDay(String path, Day parked) {
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.file) {
    return parked;
  }
  try {
    final file = File(path).openSync();
    final List<int> raw;
    try {
      raw = file.readSync(_maxBytes + 1);
    } finally {
      file.closeSync();
    }
    final text = ascii.decode(raw);
    if (raw.length > _maxBytes || !_isoDay.hasMatch(text)) return parked;
    return Day.tryParse(text.trimRight()) ?? parked;
  } on FileSystemException {
    return parked;
  } on FormatException {
    return parked;
  }
}
