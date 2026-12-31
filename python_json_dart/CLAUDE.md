# python_json (Dart)

JSON text exactly as Python's `json` module reads and writes it, plus the HMAC-SHA256 signature of ledger rows. The ported libraries need it: apps sign rows over the text of `json.dumps`, so one other byte makes a genuine row look forged. No Python package of its own is replaced by it.

```dart
final row = pythonJsonDecode(line);           // int, BigInt past 64 bits, NaN allowed; FormatException
pythonJsonEncode(row, sortKeys: true, compact: true);  // json.dumps(row, sort_keys=True, separators=(",", ":"))
pythonJsonEncode(row, indent: 2);             // json.dumps(row, indent=2)
rowSignature(row, key);                       // hex, over the row without its `hmac`
rowIsGenuine(row, key);                       // false for a missing or odd signature
```

## Commands

- test: `dart test` (`test/python_twin_test.dart` compares 6000 random values with live Python)
