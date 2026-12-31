import 'package:python_compat/python_compat.dart';

// Names that plausibly hold the home directory. Narrow on purpose: `root`,
// `base` and `dir` hold anything at all and would swamp the gate.
const String _home =
    '(?:home|homeDir|home_dir|HOME|userHome|user_home|homedir)';

// A first path segment: visible, and no variable. It may not end on a dot:
// `~/utils.` in prose is a sentence, not a path.
const String _rest = '[$pythonWordClass+\\-]';
const String _segment = '(?<seg>[A-Za-z0-9]$_rest*(?:\\.$_rest+)*)';
const String _s = '[$pythonSpaceClass]*';
const String _quote = '["\']';

RegExp _p(String pattern) => RegExp(pattern, unicode: true);

/// The ways to spell `<home>/<segment>`, by name.
///
/// They look for the shape, not for a list of old names: a path that is put
/// together at run time has no literal to search for.
final Map<String, RegExp> _patterns = {
  // Path.home() / "seg" and Path.home().joinpath("seg")
  'py-pathlib': _p(
    'Path\\.home\\(\\)$_s(?:/|\\.joinpath\\()$_s$_quote$_segment',
  ),
  // os.path.join(os.environ["HOME"], "seg")
  'py-environ': _p(
    'os\\.environ(?:\\.get)?[\\[(]$_s${_quote}HOME$_quote$_s[\\])]'
    '(?:$_s,$_s$_quote|$_s\\+$_s$_quote/?)$_segment',
  ),
  'py-expanduser': _p('expanduser\\($_s$_quote~/$_segment'),
  // p.join(home, 'seg'), path.join, filepath.Join
  'join-call': _p(
    '(?<![$pythonWordClass])(?:[pP]\\.)?(?:path\\.|filepath\\.)?'
    '[jJ]oin\\($_s$_home$_s,$_s$_quote$_segment',
  ),
  // path.join(os.homedir(), 'seg')
  'js-homedir': _p('homedir\\(\\)$_s,$_s$_quote$_segment'),
  // "$home/seg", "${home}/seg", f"{home}/seg"
  'interp': _p('["\'`]?\\\$\\{?$_home\\}?/$_segment'),
  'fstring': _p('\\{$_s$_home$_s\\}/$_segment'),
};

/// Every home path that [line] builds: the pattern and the first segment.
Iterable<(String, String)> firstSegments(String line) sync* {
  for (final MapEntry(key: name, value: regex) in _patterns.entries) {
    for (final match in regex.allMatches(line)) {
      yield (name, match.namedGroup('seg')!);
    }
  }
}
