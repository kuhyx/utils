import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

void main() {
  test('floats have the layout of Python', () {
    final cases = {
      1.0: '1.0',
      -0.0: '-0.0',
      0.1: '0.1',
      1e-4: '0.0001',
      1e-5: '1e-05',
      1.5e-7: '1.5e-07',
      1e15: '1000000000000000.0',
      1e16: '1e+16',
      1.25e22: '1.25e+22',
      1e100: '1e+100',
      123456.789: '123456.789',
      double.infinity: 'Infinity',
      double.negativeInfinity: '-Infinity',
    };
    for (final MapEntry(:key, :value) in cases.entries) {
      expect(pythonFloat(key), value);
    }
    expect(pythonFloat(double.nan), 'NaN');
  });

  test('a big whole number keeps every digit', () {
    const text = '[123456789012345678901234567890,-9223372036854775808]';
    expect(pythonJsonEncode(pythonJsonDecode(text), compact: true), text);
  });

  test('keys sort by code point, not by UTF-16 unit', () {
    final text = pythonJsonEncode({'🙂': 1, '\uffee': 2}, sortKeys: true);
    expect(text, r'{"\uffee": 2, "\ud83d\ude42": 1}');
  });

  test('indent leaves an empty list and map on one line', () {
    expect(
      pythonJsonEncode({'a': <Object?>[], 'b': <String, Object?>{}}, indent: 2),
      '{\n  "a": [],\n  "b": {}\n}',
    );
  });

  test('what has no JSON form is refused', () {
    expect(() => pythonJsonEncode(DateTime(2026)), throwsArgumentError);
  });

  test('a long string does not overflow the reader', () {
    final long = 'x' * 5000000;
    expect(pythonJsonDecode('"$long"'), long);
  });

  test('bytes: a byte order mark and bad UTF-8 are refused', () {
    expect(
      () => pythonJsonDecodeBytes([0xef, 0xbb, 0xbf, 0x7b, 0x7d]),
      throwsFormatException,
    );
    expect(
      () => pythonJsonDecodeBytes([0x22, 0xff, 0x22]),
      throwsFormatException,
    );
  });

  test('a changed, missing or odd signature is not genuine', () {
    const key = [1, 2, 3];
    final row = <String, Object?>{'kind': 'credit', 'amount': 1};
    row['hmac'] = rowSignature(row, key);
    expect(rowIsGenuine(row, key), isTrue);
    expect(rowIsGenuine({...row, 'amount': 2}, key), isFalse);
    expect(rowIsGenuine(row, [1, 2, 4]), isFalse);
    expect(rowIsGenuine({...row}..remove('hmac'), key), isFalse);
    expect(rowIsGenuine({...row, 'hmac': 5}, key), isFalse);
    expect(rowIsGenuine({...row, 'hmac': 'ż' * 64}, key), isFalse);
  });
}
