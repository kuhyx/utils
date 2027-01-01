import 'package:sql_drills/src/model.dart';

/// Where the reader is in a record.
enum _At { record, field, text, quoted, quote }

/// Reads [text] as Python's `csv.reader` does; an empty line is a record
/// without fields.
Rows parseCsv(String text) {
  final records = <List<String>>[];
  var fields = <String>[];
  final field = StringBuffer();
  var at = _At.record;

  void endField() {
    fields.add('$field');
    field.clear();
    at = _At.field;
  }

  void endRecord() {
    if (at != _At.record) endField();
    records.add(fields);
    fields = [];
    at = _At.record;
  }

  for (final unit in text.codeUnits) {
    final char = String.fromCharCode(unit);
    switch ((at, char)) {
      case (_At.quoted, '"'):
        at = _At.quote;
      case (_At.quoted, _):
        field.writeCharCode(unit);
      case (_At.quote, '"'):
        field.write('"');
        at = _At.quoted;
      case (_, '\n'):
        endRecord();
      case (_, ','):
        endField();
      case (_At.record || _At.field, '"'):
        at = _At.quoted;
      case _:
        field.writeCharCode(unit);
        at = _At.text;
    }
  }
  if (at != _At.record) endRecord();
  return records;
}
