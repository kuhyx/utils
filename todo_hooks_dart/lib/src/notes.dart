import 'package:python_compat/python_compat.dart';

final RegExp _field = pythonRegExp(
  '^(id|priority|status|created|updated|repo|done_check|by|evidence)'
  r': ?(.*)$',
);
final RegExp _manual = pythonRegExp(
  r'^\s*check:\s*manual\s*$',
  ignoreCase: true,
  multiLine: true,
);
final RegExp _hashes = pythonRegExp(r'^#+\s*');

String _title(String text) => pythonStrip(text).replaceFirst(_hashes, '');

/// One line of the answer of `list_tasks`.
typedef Row = ({String id, String repo, String title});

/// The rows in the answer of `list_tasks`: id, status, priority, repo, title.
List<Row> rowsOf(String text) => [
  for (final line in pythonSplitLines(text))
    if (line.split('\t') case [
      final id,
      _,
      _,
      final repo,
      ...final title,
    ] when title.isNotEmpty)
      (id: id, repo: repo, title: _title(title.join('\t'))),
];

/// The answer of `get_task`: fields, `---`, then the text of the note.
class Note {
  /// Reads [answer].
  factory Note(String answer) {
    final fields = <String, String>{};
    final lines = answer.split('\n');
    final end = lines.indexOf('---');
    var last = '';
    for (final line in end < 0 ? lines : lines.take(end)) {
      if (_field.firstMatch(line) case final found?) {
        last = found[1]!;
        fields[last] = found[2]!;
      } else if (last.isNotEmpty) {
        fields[last] = '${fields[last]}\n$line';
      }
    }
    return Note._(fields, end < 0 ? '' : lines.skip(end + 1).join('\n'));
  }

  Note._(this._fields, this._text);

  final Map<String, String> _fields;
  final String _text;

  /// Its id.
  String get id => _fields['id'] ?? '';

  /// Whether it is closed.
  bool get done => _fields['status'] == 'done';

  /// The repo it is for.
  String? get repo => _fields['repo'];

  /// The command that passes when the work is done; empty without one.
  String get check => _fields['done_check'] ?? '';

  /// Whether only a person can say that it is done.
  bool get manual => _manual.hasMatch(_text);
}

/// The start of [id], as people type it.
String short(String id) => id.length > 8 ? id.substring(0, 8) : id;
