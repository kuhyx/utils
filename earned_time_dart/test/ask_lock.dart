import 'dart:io';

import 'package:earned_time/earned_time.dart';
import 'package:python_compat/python_compat.dart';

/// Prints what the real reader of the lock says of a day.
void main(List<String> arguments) {
  final found = lockDay(Day.tryParse(arguments.single)!);
  stdout.writeln(found == null ? 'unknown' : '${found.asks} ${found.owed}');
}
