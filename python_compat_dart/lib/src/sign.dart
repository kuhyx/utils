import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:python_compat/src/write.dart';

/// The hex HMAC-SHA256 that signs a ledger [row]; its `hmac` field is left out.
String rowSignature(Map<String, Object?> row, List<int> key) {
  final text = pythonJsonEncode(
    {...row}..remove('hmac'),
    sortKeys: true,
    compact: true,
  );
  return Hmac(sha256, key).convert(ascii.encode(text)).toString();
}

/// Whether the `hmac` of [row] is genuine; a missing or odd one is not.
bool rowIsGenuine(Map<String, Object?> row, List<int> key) {
  final stored = row['hmac'];
  if (stored is! String) return false;
  final expected = rowSignature(row, key);
  if (stored.length != expected.length) return false;
  var difference = 0;
  for (var i = 0; i < expected.length; i++) {
    difference |= stored.codeUnitAt(i) ^ expected.codeUnitAt(i);
  }
  return difference == 0;
}
