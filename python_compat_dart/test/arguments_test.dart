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

  test('an option that may stand alone has a value of its own then', () {
    const top = Arguments(
      options: {
        '--top': Option(kind: Kind.integer, alone: 10),
        '--all': Option.flag(),
      },
    );
    expect(top.read(['--top']).values, {'--top': 10});
    expect(top.read(['--top', '--all']).values, {'--top': 10, '--all': true});
    expect(top.read(['--top', '-3']).values, {'--top': -3});
    expect(top.read(['--top=4', '5']).unknown, ['5']);
    expect(() => top.read(['--top', 'x']), throwsA(isA<UsageError>()));
  });

  test('an option that is not there has no entry', () {
    expect(reader.read([]).values, isEmpty);
  });
}
