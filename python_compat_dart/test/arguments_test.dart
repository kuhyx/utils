import 'package:python_compat/arguments.dart';
import 'package:test/test.dart';

void main() {
  const reader = Arguments(
    options: {
      '--only': Option(again: true),
      '--out': Option(),
      '--pair': Option(values: 2, again: true),
    },
  );

  test('an option that may come again makes one list', () {
    final (:values, rest: _, :unknown) = reader.read([
      ...['--only', 'a', '--out', 'x', '--only=b', '--out', 'y'],
      ...['--pair', '1', '2', '--pair', '3', '4'],
    ]);
    expect(unknown, isEmpty);
    expect(values, {
      '--only': ['a', 'b'],
      '--out': 'y',
      '--pair': ['1', '2', '3', '4'],
    });
  });

  test('an option that is not there has no entry', () {
    expect(reader.read([]).values, isEmpty);
  });
}
