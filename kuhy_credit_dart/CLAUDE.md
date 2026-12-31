# kuhy_credit (Dart)

Dart twin of the Python part of `../kuhy_credit`: the terminal line and the generator. The logo widget is the Flutter package `../kuhy_credit/flutter`, whose pub name is `kuhy_credit`; this one is `kuhy_credit_dart`, so an app can use both. The Tk widget has no twin: Flutter windows use the Flutter widget.

```dart
import 'package:kuhy_credit_dart/kuhy_credit_dart.dart';
creditLine(); // 'Created by kuhy https://kuhy.duckdns.org'
```

- `tool/generate.dart` writes the same seven files as `python -m generator.generate`, byte for byte. Change an emitter in both until the Python one is gone.
- `number` in `tool/src/emit.dart` rounds an exact tie to the even digit, as Python's `%g`; `toStringAsPrecision` rounds it up.
- Stricter than Python: a fault in any stack stops the write before the first file changes, and an odd count of path numbers is a clear error.

## Commands

- test: `dart test` (`test/twin_test.dart` also asks the live Python generator)
- check the generated files: `dart run tool/generate.dart --check`
