import 'dart:io';

import 'package:game_recording/game_recording.dart';

/// The made-up game of `twin_program.py`.
const Config config = Config(
  binariesDir: 'data/demo_binaries',
  envPrefix: 'DEMO',
  moments: MomentMap(
    direct: {
      ...commonDirect,
      'buy': ['buff', 'bought', 'cost'],
      'game_start': ['loadout', 'cost', 'men', 'seed'],
      'command': ['order', 'pos'],
    },
    passthroughPrefixes: ['demo_', 'milestone'],
  ),
  extraBlockingFlags: ['DEMO_BOT'],
);

Future<void> main(List<String> arguments) async =>
    exit(await runGameRecording(arguments, config));
