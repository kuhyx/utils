import 'package:flutter_web_drive/src/cli.dart';
import 'package:flutter_web_drive/src/driver.dart';
import 'package:flutter_web_drive/src/errors.dart';

/// The type of a parameter of a tool, by its name in JSON Schema.
enum ParamType {
  /// Text.
  string('a valid string'),

  /// A whole number.
  integer('a valid integer'),

  /// A number.
  number('a valid number'),

  /// Yes or no.
  boolean('a valid boolean');

  const ParamType(this.wanted);

  /// What a value of it is called.
  final String wanted;

  /// [given] as this type; null when it is not one. A number or a switch that
  /// came as text is read: models write them so.
  Object? read(Object given) => switch (this) {
    ParamType.string => given is String ? given : null,
    ParamType.integer => switch (_number(given)) {
      final num value when value == value.truncate() => value.toInt(),
      _ => null,
    },
    ParamType.number => _number(given)?.toDouble(),
    ParamType.boolean => switch ('$given'.toLowerCase()) {
      'true' || '1' || '1.0' || 'yes' || 'y' || 'on' || 't' => true,
      'false' || '0' || '0.0' || 'no' || 'n' || 'off' || 'f' => false,
      _ => null,
    },
  };

  static num? _number(Object given) {
    final value = switch (given) {
      num() => given,
      bool() => given ? 1 : 0,
      String() => num.tryParse(given.trim()),
      _ => null,
    };
    return value != null && value.isFinite ? value : null;
  }
}

/// A parameter of a tool. Without `fallback` it must be given, unless
/// it is `nullable`.
typedef Param = ({
  String name,
  ParamType type,
  Object? fallback,
  bool nullable,
});

Param _must(String name, [ParamType type = ParamType.string]) =>
    (name: name, type: type, fallback: null, nullable: false);

Param _may(String name, [ParamType type = ParamType.string]) =>
    (name: name, type: type, fallback: null, nullable: true);

Param _or(String name, ParamType type, Object fallback) =>
    (name: name, type: type, fallback: fallback, nullable: false);

final Param _app = _or('app', ParamType.string, 'default');

/// The arguments of a call, checked.
typedef Given = Map<String, Object?>;

/// One verb as a tool for an agent.
class Tool {
  const Tool._(this.name, this.about, this.params, this.run);

  /// Its name.
  final String name;

  /// What it does, for the agent.
  final String about;

  /// Its parameters.
  final List<Param> params;

  /// The call.
  final Future<String> Function(Driver driver, Given given) run;

  /// How `tools/list` tells it.
  Map<String, Object?> get listing => {
    'name': name,
    'description': about,
    'inputSchema': {
      'type': 'object',
      'title': '${name}Arguments',
      'properties': {
        for (final param in params)
          param.name: {
            'title': _title(param.name),
            if (param.nullable) ...{
              'anyOf': [
                {'type': param.type.name},
                {'type': 'null'},
              ],
              'default': null,
            } else ...{
              'type': param.type.name,
              'default': ?param.fallback,
            },
          },
      },
      if (params.any(_isRequired))
        'required': [
          for (final param in params)
            if (_isRequired(param)) param.name,
        ],
    },
    'outputSchema': {
      'type': 'object',
      'title': '${name}Output',
      'properties': {
        'result': {'title': 'Result', 'type': 'string'},
      },
      'required': ['result'],
    },
  };

  static bool _isRequired(Param param) =>
      !param.nullable && param.fallback == null;

  static String _title(String name) => [
    for (final word in name.split('_'))
      '${word[0].toUpperCase()}${word.substring(1)}',
  ].join(' ');

  /// The values of a call, or what is wrong with them.
  ({Given given, List<String> wrong}) check(Map<String, Object?> arguments) {
    final given = <String, Object?>{};
    final wrong = <String>[];
    for (final param in params) {
      final raw = arguments[param.name];
      if (!arguments.containsKey(param.name)) {
        if (_isRequired(param)) wrong.add('${param.name}\n  Field required');
        given[param.name] = param.fallback;
      } else if (param.nullable && (raw == null || raw == 'null')) {
        given[param.name] = null;
      } else {
        final value = raw == null ? null : param.type.read(raw);
        if (value == null) {
          wrong.add('${param.name}\n  Input should be ${param.type.wanted}');
        }
        given[param.name] = value;
      }
    }
    return (given: given, wrong: wrong);
  }
}

const ParamType _integer = ParamType.integer;
const ParamType _number = ParamType.number;
const ParamType _boolean = ParamType.boolean;

/// Every tool, each of them one call of the [Driver].
final List<Tool> tools = [
  Tool._(
    'start',
    'Launch (or reuse) a headless chromium unit on url with a persistent '
        'profile dir.',
    [
      _must('url'),
      _must('profile'),
      _must('cdp_port', _integer),
      _app,
      _may('unit'),
      _or('size', ParamType.string, '1400x1000'),
    ],
    (driver, given) => driver.start(
      url: given['url']! as String,
      profile: given['profile']! as String,
      cdpPort: given['cdp_port']! as int,
      unit: given['unit'] as String?,
      size: given['size']! as String,
    ),
  ),
  Tool._('stop', "Stop the app's headless chromium unit (profile kept).", [
    _app,
  ], (driver, given) => driver.stop()),
  Tool._(
    'shot',
    "Screenshot the viewport to a PNG; returns 'path WxH colours=N stddev=S'.",
    [_may('out'), _or('min_colours', _integer, 0), _app],
    (driver, given) {
      final out = given['out'] as String?;
      return driver.shot(
        out: (out ?? '').isEmpty ? null : out,
        minColours: given['min_colours']! as int,
      );
    },
  ),
  Tool._(
    'tree',
    'List semantics nodes: \'#id role "label" = "value" [tap,current,...] '
        "@x,y wxh'. row: only the row of that label.",
    [_may('filt'), _or('show_all', _boolean, false), _may('row'), _app],
    (driver, given) => driver.tree(
      filter: given['filt'] as String?,
      all: given['show_all']! as bool,
      row: given['row'] as String?,
    ),
  ),
  Tool._(
    'tap',
    'Click the node with this label (exact label or one of its lines; '
        'contains=substring).',
    [_must('label'), _or('contains', _boolean, false), _app],
    (driver, given) => driver.tap(
      given['label']! as String,
      contains: given['contains']! as bool,
    ),
  ),
  Tool._(
    'tap_xy',
    'Click at viewport CSS-pixel coordinates.',
    [_must('x', _number), _must('y', _number), _app],
    (driver, given) =>
        driver.tapAt(given['x']! as double, given['y']! as double),
  ),
  Tool._(
    'text',
    'Insert text into the focused field. Use from_file for secrets so they '
        'never appear in the transcript.',
    [_may('value'), _may('from_file'), _app],
    (driver, given) {
      final file = given['from_file'] as String? ?? '';
      final value = file.isEmpty ? given['value'] as String? : textOfFile(file);
      if (value == null) {
        throw const DriveError('text', 'pass value or from_file');
      }
      return driver.text(value);
    },
  ),
  Tool._(
    'key',
    'Press a key: Enter, Escape, Tab, Backspace, Delete, Space, Arrow*, Home, '
        'End, PageUp, PageDown.',
    [_must('name'), _app],
    (driver, given) => driver.key(given['name']! as String),
  ),
  Tool._(
    'scroll',
    'Mouse-wheel scroll by (dx, dy) at (at_x, at_y), default viewport center.',
    [
      _must('dx', _number),
      _must('dy', _number),
      _may('at_x', _number),
      _may('at_y', _number),
      _app,
    ],
    (driver, given) => driver.scroll(
      given['dx']! as double,
      given['dy']! as double,
      at: switch ((given['at_x'], given['at_y'])) {
        (final double x, final double y) => (x, y),
        _ => null,
      },
    ),
  ),
  Tool._(
    'wait',
    'Poll until a label (carrying flag, e.g. current/checked) is present, or '
        'absent with gone; timeout <= 50 s, screenshot on failure.',
    [
      _must('label'),
      _or('timeout', _number, 10.0),
      _or('contains', _boolean, false),
      _or('gone', _boolean, false),
      _may('flag'),
      _may('row'),
      _app,
    ],
    (driver, given) => driver.wait(
      given['label']! as String,
      timeout: given['timeout']! as double,
      contains: given['contains']! as bool,
      gone: given['gone']! as bool,
      flag: given['flag'] as String?,
      row: given['row'] as String?,
    ),
  ),
  Tool._(
    'eval_js',
    'Evaluate JavaScript in the page; returns the JSON value.',
    [_must('expr'), _app],
    (driver, given) => driver.eval(given['expr']! as String),
  ),
  Tool._(
    'console',
    'Console errors (and optionally warnings) since page load.',
    [
      _or('limit', _integer, 20),
      _or('warnings', _boolean, false),
      _or('fail_on_error', _boolean, false),
      _app,
    ],
    (driver, given) => driver.console(
      limit: given['limit']! as int,
      warnings: given['warnings']! as bool,
      failOnError: given['fail_on_error']! as bool,
    ),
  ),
];
