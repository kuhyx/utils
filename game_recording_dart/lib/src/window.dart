import 'package:game_recording/src/procs.dart';

/// Smaller is a helper window, not the game.
const int _smallest = 64;

/// So many looks in a row must find the same window.
const int _stable = 3;

/// A window on the screen that one can see. Two of the same id and size are
/// equal.
typedef Window = ({int id, int width, int height});

/// What `xdotool` says; nothing when it cannot answer.
Future<String> _ask(List<String> words) async {
  try {
    return await outputOf([
      'xdotool',
      ...words,
    ], limit: const Duration(seconds: 10));
  } on ProgramError {
    return '';
  }
}

Future<Window?> _geometry(String id) async {
  final answer = await _ask(['getwindowgeometry', '--shell', id]);
  final fields = {
    for (final line in answer.split('\n'))
      if (line.indexOf('=') case final cut when cut > 0)
        line.substring(0, cut): int.tryParse(line.substring(cut + 1).trim()),
  };
  return switch ((int.tryParse(id), fields['WIDTH'], fields['HEIGHT'])) {
    (final int id, final int width, final int height) => (
      id: id,
      width: width,
      height: height,
    ),
    _ => null,
  };
}

/// The largest window of the process [pid], or null when it has none yet.
Future<Window?> largestWindow(int pid) async {
  final ids = await _ask(['search', '--onlyvisible', '--pid', '$pid']);
  Window? best;
  for (final id in ids.split(RegExp(r'\s+')).where((id) => id.isNotEmpty)) {
    final window = await _geometry(id);
    if (window == null) continue;
    if (window.width < _smallest || window.height < _smallest) continue;
    if (best != null &&
        window.width * window.height <= best.width * best.height) {
      continue;
    }
    best = window;
  }
  return best;
}

/// The window of [game] as soon as its id and size stay the same (it resizes
/// while it starts); null when it ends or [limit] passes.
Future<Window?> stableWindow(
  Child game,
  Duration limit, {
  Duration poll = const Duration(milliseconds: 250),
}) async {
  final clock = Stopwatch()..start();
  Window? last;
  var seen = 0;
  while (clock.elapsed < limit && game.running) {
    final current = await largestWindow(game.pid);
    seen = current != null && current == last ? seen + 1 : 1;
    last = current;
    if (current != null && seen >= _stable) return current;
    await game.endsWithin(poll);
  }
  return null;
}
