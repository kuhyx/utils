import 'package:game_recording/src/procs.dart';
import 'package:python_compat/python_compat.dart';

/// The encoder of the graphics card: it leaves the time of a frame alone.
const String nvenc = 'h264_nvenc';

/// The encoder on the CPU.
const String x264 = 'libx264';

/// Above 1440p the best preset is too slow on the RTX 3090: 0.78 of real time
/// at 4K, where `p4` does 1.6. At 2560x1440 it does 1.7.
const int _bestPresetPixels = 2560 * 1440;

/// x11grab stamps a frame 1 to 2 frames after the screen showed it (measured at
/// 60 and 120 fps), so the picture moves back by the middle of that.
const double _grabDelayFrames = 1.5;

/// How much `-shortest` may hold back; a stop loses about this much.
const int _shortestSeconds = 1;

/// Neither encoder works here.
class NoEncoderError implements Exception {
  /// Creates the error.
  const NoEncoderError();

  @override
  String toString() => 'neither $nvenc nor $x264 is usable';
}

/// What a recorder must know of one part.
class Spec {
  /// Creates the facts of one part.
  const Spec({
    required this.windowId,
    required this.fps,
    required this.t0,
    required this.out,
    this.audio = 'default',
    this.display = ':0',
    this.width = 0,
    this.height = 0,
  });

  /// The window of the game.
  final int windowId;

  /// Frames in a second.
  final int fps;

  /// The unix time at which the timeline starts.
  final double t0;

  /// The file to write.
  final String out;

  /// `default`, `lavfi` for the silence of a test, or a source of pulse.
  final String audio;

  /// The X display.
  final String display;

  /// The width of the window; an odd side loses one pixel, as h264 needs it.
  final int width;

  /// The height of the window.
  final int height;
}

/// The best encoder of [usable].
String pickEncoder(Set<String> usable) => [
  nvenc,
  x264,
].firstWhere(usable.contains, orElse: () => throw const NoEncoderError());

/// The encoders that really make one frame here; one in the list of ffmpeg may
/// still not work. A busy PC or no ffmpeg at all only means that none works:
/// the game must start.
Future<Set<String>> usableEncoders() async {
  final usable = <String>{};
  for (final name in [nvenc, x264]) {
    try {
      await outputOf([
        ...['ffmpeg', '-v', 'error', '-f', 'lavfi'],
        ...['-i', 'color=size=256x256:rate=1', '-frames:v', '1'],
        ...['-c:v', name, '-f', 'null', '-'],
      ], limit: const Duration(seconds: 20));
      usable.add(name);
    } on ProgramError {
      continue;
    }
  }
  return usable;
}

List<String> _codec(String name, Spec spec) {
  if (name != nvenc) {
    return [
      ...['-c:v', x264, '-crf', '16', '-preset', 'veryfast'],
      ...['-pix_fmt', 'yuv420p', '-g', '60'],
    ];
  }
  final best = spec.width * spec.height <= _bestPresetPixels;
  return [
    ...['-c:v', nvenc, '-preset', if (best) 'p7' else 'p4', '-tune', 'hq'],
    ...['-rc', 'vbr', '-cq', '17', '-b:v', '0', '-g', '60'],
  ];
}

/// The command of ffmpeg that records one part; SIGINT makes it finish the
/// file.
///
/// Every stamp is the clock of the wall (`-copyts`), moved so that the file
/// starts at `t0`. So the telemetry, which has unix times too, fits it without
/// a guess how long ffmpeg took to start.
///
/// `-shortest` ends it when the window goes away, the sign for a new part. With
/// pulse audio its queue holds up to `-shortest_buf_duration` of frames and a
/// SIGINT drops them: at the 10 s of ffmpeg a part lost its last 10 s
/// (2026-12-05). The silence of a test runs ahead of the clock, so there the
/// small queue cost 40% of the frames and it keeps the large one. ffmpeg 9.1
/// refuses `-thread_queue_size` before an input.
List<String> grabCommand(Spec spec, String encoder) {
  final silent = spec.audio == 'lavfi';
  final source = spec.audio == 'default' ? '@DEFAULT_MONITOR@' : spec.audio;
  return [
    ...['ffmpeg', '-hide_banner', '-loglevel', 'warning', '-nostdin', '-y'],
    ...['-use_wallclock_as_timestamps', '1'],
    ...['-itsoffset', pythonFixed(-_grabDelayFrames / spec.fps, 6)],
    ...['-f', 'x11grab', '-window_id', '0x${spec.windowId.toRadixString(16)}'],
    ...['-framerate', '${spec.fps}', '-draw_mouse', '0', '-i', spec.display],
    if (silent) ...[
      '-f',
      'lavfi',
      '-i',
      'anullsrc=r=48000:cl=stereo',
    ] else ...[
      '-f',
      'pulse',
      '-i',
      source,
    ],
    ...['-copyts', '-output_ts_offset', pythonFixed(-spec.t0, 6)],
    if (spec.width.isOdd || spec.height.isOdd) ...[
      '-vf',
      'crop=trunc(iw/2)*2:trunc(ih/2)*2',
    ],
    ..._codec(encoder, spec),
    ...['-c:a', 'flac'],
    // The silence has no clock of its own, so it takes the one of the wall.
    if (silent) ...['-af', "asetpts='RTCTIME/(1000000*TB)'"],
    '-shortest',
    if (!silent) ...['-shortest_buf_duration', '$_shortestSeconds'],
    ...['-f', 'matroska', spec.out],
  ];
}
