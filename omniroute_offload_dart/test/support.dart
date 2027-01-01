import 'dart:convert';
import 'dart:io';

import 'package:omniroute_offload/omniroute_offload.dart';

/// One home with its programs and its servers: docker, `gh`, `notify-send`,
/// the gateway, the signal bot and the hub are all fakes that files in
/// [folder] steer.
class World {
  World._(this.folder, this._server) {
    _server.listen(_answer);
  }

  static Future<World> start(Directory folder) async {
    Directory('${folder.path}/bin').createSync(recursive: true);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final world = World._(folder, server);
    for (final MapEntry(:key, :value) in _programs.entries) {
      final file = world.file('bin/$key')
        ..writeAsStringSync('#!/bin/bash\n$value');
      Process.runSync('chmod', ['+x', file.path]);
    }
    for (final tool in _tools) {
      Link(world.file('bin/$tool').path).createSync('/usr/bin/$tool');
    }
    return world..reset();
  }

  /// The only real programs in reach. `/usr/bin` is not on the PATH: a fake
  /// that does not start would let the real docker take its place.
  static const List<String> _tools = [
    ...['cat', 'chmod', 'git', 'gunzip', 'gzip', 'rm', 'touch'],
  ];

  static const Map<String, String> _programs = {
    'docker': r'''
cd "$WORLD" || exit 9
echo "$*" >>docker.log
if [[ -e "fail_$1" ]]; then echo "no $1 today" >&2; exit 1; fi
case "$1" in
  inspect) [[ -e status ]] && cat status || { echo "no such" >&2; exit 1; } ;;
  rm) rm -f status ;;
  stop) echo exited >status ;;
  start) echo running >status ;;
  restart) echo running >status; rm -f dead ;;
  cp) cat volume ;;
  run)
    if [[ "$2" == --rm ]]; then gunzip >restored
    else
      echo running >status; rm -f dead
      if [[ -e bad_image && "${*: -1}" == "$(cat bad_image)" ]]; then touch sick
      else rm -f sick; fi
    fi ;;
esac
''',
    'gh': r'''
cd "$WORLD" || exit 9
echo "$*" >>gh.log
[[ -e "fail_gh" ]] && exit 1
echo "{\"visibility\": \"$(cat "gh_${3//\//_}")\"}"
''',
    'notify-send': r'''
cd "$WORLD" || exit 9
echo "$*" >>notify.log
[[ -e "fail_notify" ]] && { echo "no bus" >&2; exit 1; }
echo 7
''',
  };

  final Directory folder;
  final HttpServer _server;

  /// What was asked: method, path, login, cookie and body.
  final List<String> requests = [];

  /// The answer of each model; `free-best` is the combo.
  Map<String, ({int status, Object? body})> models = {};
  Object? connections;
  Object? combos;
  Object? contexts;
  Object? tags;

  /// Paths that answer with an error code.
  Map<String, int> faults = {};

  /// Whether the signal bot takes messages.
  bool signal = true;

  File file(String name) => File('${folder.path}/$name');
  bool _is(String name) => file(name).existsSync();

  String get url => 'http://127.0.0.1:${_server.port}';
  String get home => '${folder.path}/home';
  List<String> get scratch => ['${folder.path}/scratch'];

  Map<String, String> get environment => {
    'HOME': home,
    'WORLD': folder.path,
    'PATH': '${folder.path}/bin',
    'OMNIROUTE_NAME': 'omni-test',
    'OMNIROUTE_VOLUME': 'omni-vol',
    'OMNIROUTE_PORT': '${_server.port}',
    'OMNIROUTE_SIGNAL_ENV': file('signal.env').path,
    'GIT_CONFIG_GLOBAL': '/dev/null',
  };

  Gateway gateway(
    StringSink log, {
    DateTime? at,
    Duration patience = Duration.zero,
  }) => Gateway(
    environment: environment,
    log: log,
    hub: Uri.parse('$url/hub'),
    clock: at == null ? DateTime.now : () => at,
    patience: patience,
  );

  Privacy get privacy => Privacy(environment: environment, scratch: scratch);

  void write(String name, String text) => file(name)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// A world where all is well.
  void reset() {
    requests.clear();
    faults = {};
    signal = true;
    models = {comboName: answer('OK')};
    connections = <Object?>[];
    combos = <Object?>[];
    contexts = <Object?>[];
    tags = <Object?>[];
    for (final entry in folder.listSync()) {
      if (!entry.path.endsWith('/bin')) entry.deleteSync(recursive: true);
    }
    write('status', 'running\n');
    write('volume', 'the data żó');
    write('home/.config/omniroute/api_key', 'key\n');
    write('home/.config/omniroute/admin_password', 'pass word\n');
    write(
      'signal.env',
      '# the bot\nAPI_BASE_URL = $url/signal\nPHONE_NUMBER=+1\n'
          'TRUSTED_INVITERS=+2, +3\n',
    );
    write('scratch/a.txt', 'a');
  }

  Future<void> stop() => _server.close(force: true);

  /// The files that tell what happened, with the address taken out.
  Map<String, String> get left => {
    for (final entry in folder.listSync(recursive: true).whereType<File>())
      if (!entry.path.contains('/bin/') &&
          !entry.path.endsWith('/lock') &&
          !entry.path.contains('/.git/'))
        entry.path.substring(folder.path.length + 1): plain(
          entry.path.endsWith('.gz') && entry.lengthSync() > 3
              ? '${entry.statSync().modeString()} '
                    '${utf8.decode(gzip.decode(entry.readAsBytesSync()))}'
              : entry.readAsStringSync(),
        ),
  };

  /// [text] without what differs between two worlds.
  String plain(String text) => text
      .replaceAll('${_server.port}', 'PORT')
      .replaceAll(folder.path, 'WORLD');

  Future<void> _answer(HttpRequest request) async {
    final body = await utf8.decodeStream(request);
    final path = request.uri.path;
    String? header(String name) => request.headers.value(name);
    requests.add(
      plain(
        '${request.method} ${request.uri} ${header('authorization')} '
        '${header('cookie')} ${header('content-type')} $body',
      ),
    );
    final response = request.response;
    if (_is('dead') && !path.startsWith('/signal') && path != '/hub') {
      // The line breaks without an answer.
      (await response.detachSocket(writeHeaders: false)).destroy();
      return;
    }
    Object? said;
    var status = faults[path] ?? 200;
    if (status == 200) {
      switch (path) {
        case '/api/auth/login':
          response.headers.add('set-cookie', 'auth=t0k=; Path=/; HttpOnly');
          said = {'ok': true};
        case '/v1/chat/completions':
          final model = (jsonDecode(body) as Map)['model'];
          final known = _is('sick') ? null : models[model];
          status = known?.status ?? 503;
          said = known?.body ?? 'nobody is there żó';
        case '/api/providers':
          said = connections;
        case '/api/combos' when request.method == 'GET':
          said = combos;
        case '/v1/models':
          said = contexts;
        case '/hub':
          said = {'results': tags};
        case '/signal/v2/send' when !signal:
          status = 400;
      }
    }
    response.statusCode = status;
    if (said != null) {
      response.add(utf8.encode(said is String ? said : jsonEncode(said)));
    }
    await response.close();
  }
}

/// A chat answer with [text].
({int status, Object? body}) answer(Object? text, {Object? usage}) => (
  status: 200,
  body: {
    'model': 'some/model',
    'choices': [
      {
        'message': {'role': 'assistant', 'content': text},
      },
    ],
    'usage': ?usage,
  },
);
