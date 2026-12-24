import 'dart:typed_data';

const _soundAlike = ['ck', 'iy', 'vw'];

const _keyRows = ['1234567890', 'qwertyuiop', 'asdfghjkl', 'zxcvbnm'];

/// How far each row of keys sits to the right of the letter q.
const _rowShift = [-0.5, 0.0, 0.25, 0.75];

/// `_near[a * 128 + b]` is 1 when one letter is easily typed for the other.
final Uint8List _near = _nearTable();

/// Whether two letters touch on the keyboard or sound the same.
bool isNear(int a, int b) => a < 128 && b < 128 && _near[a * 128 + b] == 1;

Uint8List _nearTable() {
  final table = Uint8List(128 * 128);
  void add(int a, int b) {
    table[a * 128 + b] = 1;
    table[b * 128 + a] = 1;
  }

  for (final pair in _soundAlike) {
    add(pair.codeUnitAt(0), pair.codeUnitAt(1));
  }
  final keys = [
    for (final (row, letters) in _keyRows.indexed)
      for (final (x, letter) in letters.codeUnits.indexed)
        (letter: letter, row: row, x: x + _rowShift[row]),
  ];
  for (final a in keys) {
    for (final b in keys) {
      if (a.letter != b.letter &&
          (a.row - b.row).abs() <= 1 &&
          (a.x - b.x).abs() <= 1) {
        add(a.letter, b.letter);
      }
    }
  }
  return table;
}
