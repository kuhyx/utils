/// One line of telemetry, as the game wrote it.
typedef Row = Map<String, Object?>;

/// One moment with a time, made from telemetry.
typedef Moment = Map<String, Object?>;

/// Makes a moment of one line of telemetry, or null when it is none.
typedef Classifier = Moment? Function(Row row);

/// Finds the moments that need several lines of telemetry.
typedef SessionRule = List<Moment> Function(List<Row> rows);

/// Entries that any dev telemetry has, with the fields worth keeping.
const Map<String, List<String>> commonDirect = {
  'session_start': [],
  'hub_open': [],
  'pause_open': [],
  'pause_close': ['paused_s'],
  'quit': ['reason'],
  'session_end': ['reason', 'elapsed_s'],
};

/// Arguments of a game that only a bot or a test run has.
const List<String> botArguments = [
  '--autodrive',
  '--result-file=',
  '--expect-window=',
  '--screenshot-dir=',
  '--save-dir=',
];

/// Which entries of the telemetry are moments worth a time.
class MomentMap {
  /// Creates the map.
  const MomentMap({
    this.direct = commonDirect,
    this.passthroughPrefixes = const [],
    this.gameEndFields = const ['outcome', 'elapsed_s'],
    this.errorKinds = const {'error', 'script_error', 'shader_error'},
    this.hitchMergeSeconds = 2,
    this.classifiers = const [],
    this.sessionRules = const [],
  });

  /// The name of an event and the fields to keep; one entry is one moment.
  final Map<String, List<String>> direct;

  /// Events whose names start so are moments as they are.
  final List<String> passthroughPrefixes;

  /// The fields of a `game_end` moment.
  final List<String> gameEndFields;

  /// The kinds of `engine_error` that are a moment; warnings are noise.
  final Set<String> errorKinds;

  /// `hitch` entries closer than this are one moment.
  final double hitchMergeSeconds;

  /// More rules for one entry, tried before the own ones.
  final List<Classifier> classifiers;

  /// More rules over the whole session.
  final List<SessionRule> sessionRules;
}

/// What a game tells the recorder. The package knows no game.
class Config {
  /// Creates the settings of one game.
  const Config({
    required this.binariesDir,
    required this.envPrefix,
    this.moments = const MomentMap(),
    this.botArgs = botArguments,
    this.extraBlockingFlags = const [],
    this.binariesEnv = '',
  });

  /// The folder of its binaries below the home folder; `feedback/` in it has
  /// the telemetry and the recordings.
  final String binariesDir;

  /// How its environment variables start: `GAME` for `GAME_NO_RECORD`.
  final String envPrefix;

  /// Which telemetry is a moment.
  final MomentMap moments;

  /// Arguments that mark the run of a bot or a test, which is never recorded.
  final List<String> botArgs;

  /// More variables that stop the recording when they are `1`.
  final List<String> extraBlockingFlags;

  /// Another name for the variable `<prefix>_BINARIES`.
  final String binariesEnv;

  /// The variable `<prefix>_<suffix>`.
  String envName(String suffix) => '${envPrefix}_$suffix';

  /// Variables that count only as `1` and stop the recording.
  List<String> get blockingFlags => [
    envName('NO_RECORD'),
    ...extraBlockingFlags,
  ];

  /// The variable with the folder of the binaries.
  String get binariesVariable =>
      binariesEnv.isEmpty ? envName('BINARIES') : binariesEnv;
}
