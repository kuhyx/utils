import 'dart:io';

import 'package:game_recording/src/config.dart';
import 'package:game_recording/src/encoder.dart';
import 'package:game_recording/src/procs.dart';
import 'package:python_compat/python_compat.dart';

// gpu-screen-recorder takes the window on the graphics card. x11grab makes the
// X server read every frame back into memory (2 GB/s at 4K60), which slows the
// game, so it is only the way out when gsr is missing or does not start. On the
// NVK driver gsr cannot take a window at all (2026-12-05).

const String _program = 'gpu-screen-recorder';

/// How long the first frame may take.
const Duration _startWait = Duration(seconds: 8);

/// A part this close to the timeline, in seconds, stays as it is.
const double _closeEnough = 0.002;

/// gsr stamps its first frame so many seconds after the screen showed it: the
/// middle of ten measurements, 76 to 98 ms (2026-11-11).
const double _delay = 0.087;

/// A gsr that records, and the unix time of its first frame.
typedef GsrPart = ({Child child, double first});

/// Whether gpu-screen-recorder is installed.
bool gsrInstalled() => findProgram(_program) != null;

/// `gsr` when it is installed; `x11grab` when it is not, when the variable
/// `<prefix>_RECORDER_BACKEND` asks for it, and for the silence of a test.
String pickBackend(
  Map<String, String> environment,
  String audio,
  Config config, {
  required bool installed,
}) {
  final asked = environment[config.envName('RECORDER_BACKEND')];
  return asked == 'x11grab' || audio == 'lavfi' || !installed
      ? 'x11grab'
      : 'gsr';
}

/// The command of gsr; SIGINT makes it finish the file. Its Opus is the best
/// that it has: FLAC is off in gsr 6.1.
List<String> gsrCommand(Spec spec) => [
  ...[_program, '-w', '${spec.windowId}', '-f', '${spec.fps}', '-fm', 'cfr'],
  ...['-k', 'h264', '-q', 'very_high', '-fallback-cpu-encoding', 'yes'],
  ...['-c', 'mkv', '-cursor', 'no', '-a'],
  if (spec.audio == 'default') 'default_output' else 'device:${spec.audio}',
  ...['-ac', 'opus', '-write-first-frame-ts', 'yes', '-v', 'no'],
  ...['-o', spec.out],
];

/// The unix time in the file `.ts` that gsr writes at its first frame; null
/// until all of it is there. Its last line has two clocks: microseconds since
/// the start of the PC and of unix time.
double? parseFirstFrame(String text) {
  if (!text.endsWith('\n')) return null;
  final last = pythonSplitLines(text).last;
  final found = RegExp(r'^[0-9]+\t([0-9]+)$').firstMatch(last);
  return found == null ? null : int.parse(found[1]!) / 1000000;
}

void _delete(String path) {
  final file = File(path);
  if (file.existsSync()) file.deleteSync();
}

/// Starts gsr; null when it does not record.
Future<GsrPart?> startGsr(
  Spec spec, {
  required String log,
  required String nice,
  Duration wait = _startWait,
}) async {
  final stamp = '${spec.out}.ts';
  _delete(stamp);
  final child = await Child.recorder(gsrCommand(spec), log: log, nice: nice);
  final clock = Stopwatch()..start();
  while (child.running && clock.elapsed < wait) {
    final first = parseFirstFrame(pythonReadText(stamp) ?? '');
    if (first != null) return (child: child, first: first - _delay);
    await child.endsWithin(const Duration(milliseconds: 50));
  }
  child.send(ProcessSignal.sigkill);
  await child.exited;
  _delete(stamp);
  _delete(spec.out);
  return null;
}

/// The command that copies [from] to [to] with every stamp moved by [seconds].
List<String> shiftCommand(String from, String to, double seconds) => [
  ...['ffmpeg', '-v', 'error', '-y', '-copyts', '-i', from, '-map', '0'],
  ...['-c', 'copy', '-output_ts_offset', pythonFixed(seconds, 6)],
  ...['-f', 'matroska', to],
];

/// The file beside [video] with another end.
String besideVideo(String video, String suffix) {
  final path = PythonPath(video);
  return (path.parent / '${path.stem}$suffix').text;
}

/// Puts a finished part of gsr on the timeline that starts at [t0]: its first
/// frame was on the screen at [first]. Copies the streams; nothing to do when
/// it is there already.
Future<void> alignPart(
  String video, {
  required double first,
  required double t0,
}) async {
  final answer = await outputOf([
    ...['ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_entries'],
    ...['stream=start_time', '-of', 'csv=p=0', video],
  ], limit: const Duration(seconds: 60));
  final start = pythonFloatOf(answer);
  if (start == null) {
    throw FormatException('ffprobe knows no start of $video');
  }
  final move = (first - t0) - start;
  if (move.abs() <= _closeEnough) return;
  final moved = besideVideo(video, '.shift.mkv');
  await outputOf(
    shiftCommand(video, moved, move),
    limit: const Duration(minutes: 10),
  );
  File(moved).renameSync(video);
}
