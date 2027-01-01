# python_compat (Dart)

The parts of Python that a port must match: JSON text, the HMAC-SHA256 signature of ledger rows, the calendar `Day`, and how Python reads a float or an ISO time. Apps sign rows over the text of `json.dumps`, so one other byte makes a genuine row look forged. All ported libraries share its `Day`. No Python package of its own is replaced by it.

```dart
final row = pythonJsonDecode(line);           // int, BigInt past 64 bits, NaN allowed; FormatException
pythonJsonEncode(row, sortKeys: true, compact: true);  // json.dumps(row, sort_keys=True, separators=(",", ":"))
pythonJsonEncode(row, indent: 2);             // json.dumps(row, indent=2)
rowSignature(row, key);                       // hex, over the row without its `hmac`
rowIsGenuine(row, key);                       // false for a missing or odd signature
const Day(2026, 10, 12) + 1;                  // date; Day.parse is date.fromisoformat
dayOfSeconds(stamp);                          // the local day of a unix time
pythonFloatOf(raw);                           // float(str(raw)), null for a ValueError
pythonInstantOf(raw);                         // datetime.fromisoformat(str(raw)), the same
pythonReprOf(text);                           // repr(text), for the messages
pythonTruthOf(raw);                           // bool(raw), of a value from JSON
pythonSplitLines(text);  pythonReadText(path);  // splitlines(); read_text(), null if unreadable
RegExp('[$pythonWordClass]', unicode: true);  // Python's \w; pythonSpaceClass is its \s
PythonPath('a//b.py').suffix;                 // PurePosixPath: parts, name, stem, relativeTo, order
```

`package:python_compat/arguments.dart` reads a command line as argparse does (`Arguments`, `Option`, `UsageError`); `lock.dart` is the flock that Python and the shell take; `xml_strict.dart` finds where a text stops being XML (`package:xml` forgives much that Python refuses).

## Commands

- test: `dart test` (the two `*_twin_test.dart` files compare thousands of random values with live Python)
