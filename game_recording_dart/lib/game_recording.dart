/// Records the dev play of a person from outside the game and puts the moments
/// of the game's telemetry on the video.
///
/// A game makes one [Config] and hands it to [runGameRecording].
library;

import 'package:game_recording/src/cli.dart';
import 'package:game_recording/src/config.dart';

export 'src/cli.dart' show runGameRecording;
export 'src/config.dart';
export 'src/moments.dart' show moment;
