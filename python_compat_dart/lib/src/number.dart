/// Python's `f"{value:g}"`: six significant digits, no zeros at the end.
String pythonGeneral(double value) {
  if (value.isNaN) return 'nan';
  final sign = value.isNegative ? '-' : '';
  if (value.isInfinite) return '${sign}inf';
  if (value == 0) return '${sign}0';
  final (:digits, :exponent) = _rounded(value, 6);
  final short = digits.replaceFirst(RegExp(r'0+$'), '');
  if (exponent < -4 || exponent >= 6) {
    final point = short.length > 1 ? '.${short.substring(1)}' : '';
    final power = '${exponent.abs()}'.padLeft(2, '0');
    return '$sign${short[0]}${point}e${exponent < 0 ? '-' : '+'}$power';
  }
  if (exponent < 0) return '${sign}0.${'0' * (-exponent - 1)}$short';
  final whole = short.padRight(exponent + 1, '0');
  final rest = whole.substring(exponent + 1);
  return '$sign${whole.substring(0, exponent + 1)}'
      '${rest.isEmpty ? '' : '.$rest'}';
}

/// Python's `f"{value:.Nf}"` with [places] digits after the point.
///
/// Dart's own `toStringAsFixed` rounds a half up, Python to the even digit.
/// Both round what the double really is. [places] is 15 at most.
String pythonFixed(double value, int places) {
  if (value.isNaN) return 'nan';
  final sign = value.isNegative ? '-' : '';
  if (value.isInfinite) return '${sign}inf';
  final text = value.abs().toStringAsFixed(places);
  if (value.abs() >= 1e21) {
    final zeros = places == 0 ? '' : '.${'0' * places}';
    return '$sign${BigInt.from(value.abs())}$zeros';
  }
  // A half is exact only in a double with few digits, so 20 places show it.
  final exact = value.abs().toStringAsFixed(20);
  final cut = exact.length - 20 + places;
  final tail = exact.substring(cut).replaceAll('.', '');
  final tie = RegExp(r'^50*$').hasMatch(tail);
  if (!tie) return '$sign$text';
  final down = exact.substring(0, places == 0 ? cut - 1 : cut);
  return '$sign${_isEven(down) ? down : text}';
}

bool _isEven(String digits) => '02468'.contains(digits[digits.length - 1]);

/// The first [keep] digits of [value], rounded.
({String digits, int exponent}) _rounded(double value, int keep) {
  final parts = value.abs().toStringAsExponential(20).split('e');
  final all = parts[0].replaceFirst('.', '');
  final exponent = int.parse(parts[1]);
  final (head, tail) = (all.substring(0, keep), all.substring(keep));
  final half = '5'.padRight(tail.length, '0').compareTo(tail);
  if (half > 0 || (half == 0 && _isEven(head))) {
    return (digits: head, exponent: exponent);
  }
  final up = '${BigInt.parse(head) + BigInt.one}';
  return up.length > keep
      ? (digits: up.substring(0, keep), exponent: exponent + 1)
      : (digits: up, exponent: exponent);
}
