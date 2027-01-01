import 'dart:io';

import 'package:omniroute_offload/src/whole.dart';
import 'package:python_compat/python_compat.dart';

const String _imageRepo = 'diegosouzapw/omniroute';
const String _firstImage = '$_imageRepo:3.8.52-web';
final RegExp _stable = RegExp(r'^([0-9]+)\.([0-9]+)\.([0-9]+)-web$');

/// One OmniRoute gateway on this machine: its container, its files, and what
/// this program needs to look after it.
class Gateway {
  /// The gateway that [environment] names; the live one without names.
  ///
  /// A test sets the rest: [clock], the page of [hub] with the newest images,
  /// the [log], and its [patience] with a gateway that starts.
  Gateway({
    Map<String, String>? environment,
    StringSink? log,
    Uri? hub,
    this.clock = DateTime.now,
    this.patience = const Duration(seconds: 90),
  }) : environment = environment ?? Platform.environment,
       log = log ?? stderr,
       hub =
           hub ??
           Uri.parse(
             'https://hub.docker.com/v2/repositories/$_imageRepo/tags'
             '?page_size=100&ordering=last_updated',
           );

  /// The variables for this program and for those it starts.
  final Map<String, String> environment;

  /// Where it says what it does.
  final StringSink log;

  /// The list of images.
  final Uri hub;

  /// The time now.
  final DateTime Function() clock;

  /// How long a container that starts may take.
  final Duration patience;

  String get _home => environment['HOME']!;

  /// The container.
  String get name => environment['OMNIROUTE_NAME'] ?? 'omniroute';

  /// The docker volume with its data.
  String get volume => environment['OMNIROUTE_VOLUME'] ?? 'omniroute-data';

  /// Where it listens.
  int get port => int.parse(environment['OMNIROUTE_PORT'] ?? '20128');

  /// Its address.
  String get url => 'http://127.0.0.1:$port';

  /// The settings of the signal bot, whose account sends the messages.
  File get signalSettings =>
      File(environment['OMNIROUTE_SIGNAL_ENV'] ?? '$_home/src/signal-bot/.env');

  /// The ranking of the models by the benchmark.
  File get order => File('$_home/.config/omniroute/order.tsv');

  /// Where the backups go.
  Directory get backups => Directory('$_home/data/backups/omniroute/$name');

  /// The file [name] of its state.
  File state(String name) =>
      File('$_home/.local/state/omniroute-gateway/${this.name}/$name');

  /// What the secret file [name] holds: `admin_password` or `api_key`.
  String secret(String name) =>
      File('$_home/.config/omniroute/$name').readAsStringSync().trim();

  /// The image it runs; the first one before any update.
  String get image {
    final pinned = pythonReadText(state('image').path)?.trim() ?? '';
    return pinned.isEmpty ? _firstImage : pinned;
  }

  set image(String image) => writeWhole(state('image'), '$image\n');

  /// The JSON object in the state file [name]; empty if there is none.
  Map<String, Object?> readState(String name) {
    try {
      final data = pythonJsonDecode(pythonReadText(state(name).path) ?? '{}');
      return data is Map<String, Object?> ? data : {};
    } on FormatException {
      return {};
    }
  }

  /// Puts [data] into the state file [name].
  void writeState(String name, Map<String, Object?> data) =>
      writeWhole(state(name), pythonJsonEncode(data, sortKeys: true));
}

/// The name of the image with [tag].
String imageOf(String tag) => '$_imageRepo:$tag';

/// The part of [image] after the last colon.
String tagOf(String image) => image.substring(image.lastIndexOf(':') + 1);

/// The version of a stable `-web` image or tag; null for another one.
({int major, int minor, int patch})? versionOf(String image) {
  final match = _stable.firstMatch(tagOf(image));
  return match == null
      ? null
      : (
          major: int.parse(match[1]!),
          minor: int.parse(match[2]!),
          patch: int.parse(match[3]!),
        );
}

/// Whether the version [a] is newer than [b].
bool isNewer(
  ({int major, int minor, int patch}) a,
  ({int major, int minor, int patch}) b,
) => a.major != b.major
    ? a.major > b.major
    : a.minor != b.minor
    ? a.minor > b.minor
    : a.patch > b.patch;

/// Python's `isoformat()` of [moment] in UTC.
String isoOf(DateTime moment) {
  final utc = moment.toUtc();
  final micros = utc.microsecondsSinceEpoch.remainder(1000000);
  final part = micros == 0 ? '' : '.${'$micros'.padLeft(6, '0')}';
  return '${utc.toIso8601String().substring(0, 19)}$part+00:00';
}
