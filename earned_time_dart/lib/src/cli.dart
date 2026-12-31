import 'dart:io';
import 'dart:math';

import 'package:earned_time/src/core.dart';
import 'package:earned_time/src/focus.dart';
import 'package:earned_time/src/maturity.dart';
import 'package:earned_time/src/policy.dart';
import 'package:earned_time/src/registry.dart';
import 'package:python_compat/python_compat.dart';

/// The key that every locker signs its rows with.
const String integrityKeyPath = '/etc/workout-locker/hmac.key';

/// The gates that pay nothing back, so no verdict covers them.
const List<String> notClassified = [
  'diet-guard',
  'home-guard',
  'hosts-blocker',
  'wake-alarm',
];

const String _usage = 'usage: earned_time maturity [-h] [--json] [--day DAY]';

const String _help =
    '''
$_usage

How far to trust each gate, from its signed ledger. It only reads.

options:
  -h, --help  show this text
  --json      write JSON
  --day DAY   the day of the verdict (YYYY-MM-DD), today by default
''';

const List<String> _columns = [
  'gate',
  'level',
  'days',
  'first',
  'last',
  'confirmed_on',
  'penalty_from',
  'penalty_start',
  'reasons',
];

typedef _Gate = ({
  String gate,
  Earner earner,
  Maturity verdict,
  List<String> reasons,
});

/// Runs the command `maturity` over the ledgers in [home].
///
/// It returns the exit code: 0, or 2 for bad arguments.
int runCli(
  List<String> arguments,
  EarnedTime library, {
  required Directory home,
  required File keyFile,
  required StringSink out,
  required StringSink err,
}) {
  final _Options options;
  try {
    options = _Options.read(arguments);
  } on FormatException catch (error) {
    err
      ..writeln(_usage)
      ..writeln('earned_time: error: ${error.message}');
    return 2;
  }
  if (options.help) {
    out.write(_help);
    return 0;
  }
  final day = options.day ?? library.today;
  final gates = _gates(library, home, keyFile, day);
  if (options.json) {
    final report = {
      'day': '$day',
      'gates': [for (final gate in gates) _record(gate)],
      'not_classified': notClassified,
    };
    out.writeln(pythonJsonEncode(report, indent: 2));
    return 0;
  }
  out
    ..writeln('gate maturity on $day')
    ..writeln(_table(gates))
    ..writeln('not classified (no earn-back): ${notClassified.join(', ')}');
  return 0;
}

class _Options {
  const _Options({this.help = false, this.json = false, this.day});

  factory _Options.read(List<String> arguments) {
    var command = false;
    var json = false;
    Day? day;
    for (var i = 0; i < arguments.length; i++) {
      final argument = arguments[i];
      if (argument == '-h' || argument == '--help') {
        return const _Options(help: true);
      } else if (!command && argument == 'maturity') {
        command = true;
      } else if (command && argument == '--json') {
        json = true;
      } else if (command && argument.startsWith('--day=')) {
        day = _day(argument.substring('--day='.length));
      } else if (command && argument == '--day') {
        if (++i == arguments.length) {
          throw const FormatException('argument --day: expected one argument');
        }
        day = _day(arguments[i]);
      } else {
        throw FormatException('unknown argument: $argument');
      }
    }
    if (!command) throw const FormatException('a command is required');
    return _Options(json: json, day: day);
  }

  final bool help;
  final bool json;
  final Day? day;

  static Day _day(String text) =>
      Day.tryParse(text) ??
      (throw FormatException("argument --day: invalid date: '$text'"));
}

List<_Gate> _gates(EarnedTime library, Directory home, File keyFile, Day day) {
  final registered = library.earnersFor(day);
  final earners = {...library.allEarners(), ...registered}
    ..removeWhere((item) => item.ledger == null || item == focusWatch);
  return [
    for (final item in earners)
      _gate(
        item,
        library.maturity(
          item,
          File('${home.path}/${item.ledger}'),
          keyFile,
          day,
        ),
        day,
        alone: earners.where((other) => other.name == item.name).length == 1,
        registered: registered.contains(item),
      ),
  ];
}

_Gate _gate(
  Earner earner,
  Maturity verdict,
  Day day, {
  required bool alone,
  required bool registered,
}) {
  // Two registries may use one name for two gates.
  final folder = File(earner.ledger!).parent.path.split('/').last;
  return (
    gate: alone ? earner.name : '${earner.name}:$folder',
    earner: earner,
    verdict: verdict,
    reasons: [
      ...verdict.reasons,
      if (!registered)
        'not in the registry on $day: neither paid nor penalised',
    ],
  );
}

Map<String, Object?> _record(_Gate gate) {
  final verdict = gate.verdict;
  return {
    'gate': gate.gate,
    'name': verdict.name,
    'ledger': gate.earner.ledger,
    'level': verdict.level.text,
    'credit_days': verdict.creditDays,
    'credit_rows': verdict.creditRows,
    'first_credit': verdict.firstCredit?.toString(),
    'last_credit': verdict.lastCredit?.toString(),
    'confirmed_on': verdict.confirmedOn?.toString(),
    'penalty_from': verdict.penaltyFrom?.toString(),
    'penalty_start': verdict.penaltyStart?.toString(),
    'checked': verdict.checked,
    'reasons': gate.reasons,
  };
}

String _table(List<_Gate> gates) {
  final rows = [
    _columns,
    for (final (:gate, earner: _, :verdict, :reasons) in gates)
      [
        gate,
        verdict.level.text,
        '${verdict.creditDays}',
        for (final day in [
          verdict.firstCredit,
          verdict.lastCredit,
          verdict.confirmedOn,
          verdict.penaltyFrom,
          verdict.penaltyStart,
        ])
          day?.toString() ?? '-',
        reasons.join('; '),
      ],
  ];
  // The last column has no fixed width.
  final widths = [
    for (var i = 0; i < _columns.length - 1; i++)
      rows.map((row) => row[i].length).reduce(max),
  ];
  return [
    for (final row in rows)
      [
        for (var i = 0; i < widths.length; i++) row[i].padRight(widths[i]),
        row.last,
      ].join('  ').trimRight(),
  ].join('\n');
}
