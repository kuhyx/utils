import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/one_word_count.dart';
import 'package:repo_contract/src/text_split.dart';

/// One text on the screen, and its line.
typedef Shown = ({int line, String text});

/// Reads a piece of HTML.
typedef Page = Iterable<Shown> Function(String text);

final RegExp _token = pythonRegExp(
  r"""(?P<block>/\*.*?\*/)|(?P<slash>//[^\n]*)|(?P<hash>\#[^\n]*)|(?P<raw>\b[rR](?:'''.*?'''|\"\"\".*?\"\"\"|'[^'\n]*'|\"[^\"\n]*\"))|(?P<long>'''|\"\"\")|(?P<quote>['\"`])|(?P<open>[(\[{])|(?P<shut>[)\]}])|(?P<comma>[,;])""",
  dotAll: true,
);
final RegExp _callee = pythonRegExp(r'([\w.]*\w)\s*(?:<[\w<>?, .]*>)?\s*$');
final RegExp _argument = pythonRegExp(
  r'''^\s*(?:const\s+)?["']?([\w-]+)["']?\s*(?::(?!:)|=(?!=|>))''',
);

/// Its arms are texts of the argument it stands in.
final RegExp _switch = pythonRegExp(r'\b(?:switch|when)\s*\([^{}]*\)\s*$');

/// Also `HINT := ` and `hint: string = `.
final RegExp _assigned = pythonRegExp(r'([\w.\]\[]+)\s*(?::\s*\w*\s*)?=\s*$');
final RegExp _inCallee = pythonRegExp(r'[\w.]');
final RegExp _inAssigned = pythonRegExp(r'[\w.\]\[\s:]');

/// Arguments a widget paints, in any call.
final RegExp painted = pythonRegExp(
  r'(?!commit|debugLabel)(?:\w*(?:[tT]itle|[tT]ooltip|[hH]int|[lL]abel'
  '|[mM]essage|[cC]aption|[hH]eadline|[hH]eading|[pP]laceholder)|text'
  '|word|helperText|errorText|prefixText|suffixText|counterText|body'
  r'|detail|summary|note|tip)$',
);

/// What a screen reader says.
final RegExp spoken = pythonRegExp(
  r'^spoken$|^App(?:Tap|DayCell|Dot|Photo|Pill\.icon)\.label$|[sS]emantic'
  '|[aA]11y|[aA]ria|contentDescription|content_desc|accessib',
);

/// Arguments that name a thing for the code.
final RegExp unseen = pythonRegExp(
  r'(?:\w*(?:[kK]ey|[iI]d|[pP]ath|[uU]rl|[uU]ri|[nN]ame'
  '|[fF]amily(?:Fallback)?|[aA]sset|[pP]attern|[fF]ormat|[sS]chema'
  '|[tT]ype|[pP]rompt|[sS]ql|[rR]eason|[sS]lug|[lL]ocale|[cC]lass'
  '|[sS]tyle)|debugLabel|restorationId|package|_?source|code|kind'
  '|commit_?[mM]essage|query|where|orderBy|command|args|headers|env'
  '|fontFeatures|charset|encoding|mime|skip|show|d|viewBox|className|rel'
  r'|(?:\w+\.)+(?:why|reason))$',
);

/// Calls that paint nothing: what they say goes to a log, a caller, a server
/// or a screen reader.
final RegExp silent = pythonRegExp(
  '(?:.*(?:Exception|Error|Failure|Key|Regex|RegExp|Uri|Channel|Semantics'
  '|Logger|Request|Response|Process|File|Path|Directory|Option|Query'
  '|(?:set|add|get|[qQ]uest|[hH]ttp)Header|Prompt|Schema|Pragma'
  '|Deprecated|Test|Group|Parser|DateFormat|JsonKey|ToolAnnotations'
  r'|FastMCP))$|(?:.*\.)?log\w*(?:Warning|Error|Event|Info)$|.*Log\.event$'
  r'|(?:.*\.)?(?!show|open)[a-z]\w*Log$|(?:.*\.)?put_?[fF]ile\w*$'
  r'|.*Error\.\w+$|(?:.*\.)?(?:log|_log|print|debugPrint|_?warn_once|warn'
  r'|warning|info|debug|error|exception|severe|fine|assert\w*|throwError'
  '|require|check|run|exec|execute|executemany|prepare|rawQuery|rawInsert'
  '|query|select|add_argument|add_parser|parse|contains|startsWith'
  '|endsWith|startswith|endswith|split|replaceAll|replace|indexOf|test'
  '|group|describe|it|expect|if|while|removesuffix|removeprefix|fail'
  '|matches|match|invokeMethod|getenv|get|compile|sub|search|findall|echo'
  '|write|writeln|exit|matchMedia|delete_file|postMessage|stringify'
  '|querySelector|querySelectorAll|getElementById|addEventListener'
  r'|setAttribute|setProperty|customStatement|reason|tool|resource)$',
);

/// Calls that paint what they are given first, whatever its name.
final RegExp builders = pythonRegExp(
  r'(?:.*\.)?(?:setText|setTitle|setMessage|setHint|setContentTitle'
  '|setContentText|setSubText|setTicker|bigText|setBigContentTitle'
  '|setSummaryText|addAction|makeText|showToast|showError|showInfo|toast'
  '|alert|confirm|showinfo|showerror|showwarning|askyesno|askokcancel'
  '|wm_title|setWindowTitle|setToolTip|setPlaceholderText|set_text'
  '|set_label|set_title|set_tooltip_text|osd_message|_?notify|set_status'
  '|_?show_(?:error|message|status)|notify-send|create_text|add_button'
  r'|set_tooltip)$',
);

/// Names that a text is set on.
final RegExp fields = pythonRegExp(
  r'(?:.*\.)?(?:textContent|innerText|innerHTML|text|Text|title|hint'
  '|tooltip_text|hint_tooltip|placeholder_text|PlaceholderText'
  '|placeholder|dialog_text|ok_button_text|(?:[A-Z]+_)*(?:HINT|TITLE'
  r'|LABEL|TOOLTIP|CAPTION|PLACEHOLDER|FOOTER)S?)$',
);
final RegExp _statement = pythonRegExp(
  r'^\s*(?:import|export|part|from|library|package|use|throw|raise|extends'
  r'|case)\b',
);

/// What follows a literal that picks, not one that is painted.
final RegExp _key = pythonRegExp(r'\s*(?:\]?\s*[:=](?!=)|\)?\s*=>|->|\])');

/// A piece of JavaScript in a string.
final RegExp _script = pythonRegExp(r'=>\s*\{|\bdocument\.\w+\(');
final RegExp _plainHole = pythonRegExp(r'''\{[^{}\n'"`]*\}''');
final RegExp _nameHole = pythonRegExp(r'\$[A-Za-z_]\w*');
final RegExp _joins = pythonRegExp(r'\s*\+?\s*', full: true);

/// `pattern.match(text)`.
bool starts(RegExp pattern, String text) => pattern.matchAsPrefix(text) != null;

/// The literal that opens with [mark] before [start]: its end, its text with
/// [hole] for each `$x`, `{x}` or `${...}`, and where the last kind is.
(int, String, List<(int, int)>) _literal(String src, int start, String mark) {
  final out = StringBuffer();
  final holes = <(int, int)>[];
  var at = start;
  while (at < src.length) {
    final char = src[at];
    if (src.startsWith(mark, at)) {
      return (at + mark.length, '$out', holes);
    }
    if (char == '\n' && mark.length == 1 && mark != '`') break;
    final found = switch (char) {
      '{' => _plainHole.matchAsPrefix(src, at),
      r'$' => _nameHole.matchAsPrefix(src, at),
      _ => null,
    };
    if (char == r'\') {
      final next = at + 1 < src.length ? src[at + 1] : 'n';
      out.write(next == 'n' || next == 't' ? ' ' : next);
      at += 2;
    } else if (src.startsWith(r'${', at)) {
      final from = at += 2;
      for (var depth = 1; at < src.length && depth > 0; at++) {
        if (src[at] == '{') depth++;
        if (src[at] == '}') depth--;
      }
      holes.add((from, at - 1));
      out.write(hole + '\n' * newlines(src, from, at));
    } else if (found != null) {
      at = found.end;
      out.write(hole);
    } else {
      out.write(char);
      at++;
    }
  }
  // A backslash at the very end steps over it.
  return (at < src.length ? at : src.length, '$out', holes);
}

/// Where [text] ends without the spaces after it.
int _end(String text) {
  var end = text.length;
  while (end > 0 && pythonStrip(text[end - 1]).isEmpty) {
    end--;
  }
  return end;
}

/// Where the letters before [end] start that are all in [letters].
int _tail(String text, int end, RegExp letters) {
  var from = end;
  while (from > 0 &&
      (text.codeUnitAt(from - 1) & 0xF800 == 0xD800 ||
          letters.hasMatch(text[from - 1]))) {
    from--;
  }
  return from;
}

/// The name that [text] gives a value to at its end.
///
/// [text] can be a whole file, and a search tries every place of it. So it
/// gets only the letters before the `=` that can be in a match.
String? _assignedTo(String text) {
  final sign = _end(text) - 1;
  if (sign < 0 || text[sign] != '=') return null;
  final from = _tail(text, sign, _inAssigned);
  return _assigned.firstMatch(text.substring(from))?[1];
}

/// The name of the call whose bracket opens after [text].
String? _calleeOf(String text) {
  final end = _end(text);
  // After `>` the name stands before the types.
  final from = end > 0 && text[end - 1] == '>'
      ? 0
      : _tail(text, end, _inCallee);
  return _callee.firstMatch(text.substring(from))?[1];
}

/// Whether [text] ends in the head of a switch.
bool _opensSwitch(String text) {
  final end = _end(text);
  return end > 0 && text[end - 1] == ')' && _switch.hasMatch(text);
}

/// Whether the place of a literal puts it on the screen.
bool _paints(String call, String argument, String before, {required bool ui}) {
  if (spoken.hasMatch(argument) ||
      spoken.hasMatch('$call.$argument') ||
      starts(silent, call) ||
      starts(_statement, before)) {
    return false;
  }
  if (_assignedTo(before) case final field?) {
    return starts(fields, field) ||
        (ui && !starts(unseen, field) && !spoken.hasMatch(field));
  }
  if (argument.isNotEmpty) {
    return starts(painted, argument) || (ui && !starts(unseen, argument));
  }
  return ui || starts(builders, call);
}

/// An open bracket.
class _Open {
  _Open(this.call, this.since, this.under);

  String call;

  /// Where the current argument starts.
  int since;

  /// The name a list stands under.
  final String under;
}

/// Every painted literal of [src] (rule: one_word.dart).
///
/// A line regex misses a text that an app hands to a helper of its own, or
/// picks with `? :`. So this walks the source once, keeps the open brackets,
/// and knows for each literal its call (`Text`) and its argument (`tooltip`).
/// In a file that builds screens ([ui]) each text counts unless its place says
/// it is not painted; elsewhere only a known place does. With [hashes] a `#`
/// opens a comment; [page] reads a literal that is a piece of HTML.
List<Shown> shownIn(
  String src, {
  required bool ui,
  bool hashes = false,
  Page? page,
}) {
  final out = <Shown>[];
  final stack = [_Open('', 0, '')];
  // `wait`: a text whose other half may follow. `hidden`: where a text ended
  // that is not painted; its other half is not either.
  Shown? wait;
  var (at, ended, hidden) = (0, 0, -1);
  // The line at `counted`: no count starts at the top again.
  var (line, counted) = (1, 0);
  while (true) {
    final token = _token.allMatches(src, at).firstOrNull;
    if (token == null) break;
    final (sign, start) = (token[0]!, token.start);
    at = token.end;
    final slash = sign.startsWith('//');
    if ((sign[0] == '#' && !hashes) || (slash && hashes)) {
      at = start + 1;
    } else if (sign[0] == '#' || slash || sign.startsWith('/*')) {
      // A comment before an argument is no part of its name.
      if (pythonStrip(src.substring(stack.last.since, start)).isEmpty) {
        stack.last.since = at;
      }
    } else if ('([{'.contains(sign)) {
      final callee = sign == '('
          ? _calleeOf(src.substring(start < 80 ? 0 : start - 80, start))
          : null;
      final outer = stack.last;
      final before = src.substring(outer.since, start);
      // A list, a pair or a switch hands its texts to the call around it, and
      // so does a map given to a log; a block or a map starts afresh.
      final keeps =
          sign == '[' ||
          (sign == '(' && callee == null) ||
          _opensSwitch(before) ||
          (sign == '{' &&
              starts(silent, outer.call) &&
              pythonStrip(before).isEmpty);
      stack.add(
        keeps
            ? _Open(
                outer.call,
                at,
                _argument.matchAsPrefix(before)?[1] ?? outer.under,
              )
            : _Open(callee ?? '', at, ''),
      );
    } else if (')]}'.contains(sign)) {
      if (stack.length > 1) stack.removeLast();
    } else if (sign == ',' || sign == ';') {
      stack.last.since = at;
    } else if (sign.length == 1 || sign == "'''" || sign == '"""') {
      line += newlines(src, counted, start);
      counted = start;
      final (end, text, holes) = _literal(src, at, sign);
      at = end;
      final open = stack.last;
      final before = src.substring(open.since, start);
      if (text == 'notify-send') {
        open.call = text;
        continue;
      }
      if (page != null && text.contains('</')) {
        for (final hit in page('>$text<')) {
          out.add((line: line + hit.line - 1, text: hit.text));
        }
        for (final (left, right) in holes) {
          final up = newlines(src, 0, left);
          final code = left < right ? src.substring(left, right) : '';
          for (final hit in shownIn(code, ui: false, page: page)) {
            out.add((line: up + hit.line, text: hit.text));
          }
        }
        continue;
      }
      final key = _key.matchAsPrefix(
        src.substring(at, at + 12 < src.length ? at + 12 : src.length),
      );
      // 'two ' 'halves' are one text.
      if (wait != null &&
          _joins.hasMatch(src.substring(ended, start)) &&
          !(key?[0]!.contains('->') ?? false)) {
        wait = (line: wait.line, text: wait.text + text);
        ended = at;
        continue;
      }
      if (wait != null) out.add(wait);
      wait = null;
      if (hidden >= 0 && _joins.hasMatch(src.substring(hidden, start))) {
        hidden = at;
        continue;
      }
      hidden = -1;
      if ((key == null || before.contains('?')) && !_script.hasMatch(text)) {
        final argument = _argument.matchAsPrefix(before)?[1] ?? open.under;
        if (_paints(open.call, argument, before, ui: ui)) {
          wait = (line: line, text: text);
          ended = at;
        } else {
          hidden = at;
        }
      }
    }
  }
  if (wait != null) out.add(wait);
  return out;
}
