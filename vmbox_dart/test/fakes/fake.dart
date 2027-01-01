/// Every program of the host that `vm` calls, as a fake: qemu with a guest in
/// it, ssh and scp to that guest, sudo, qemu-img and so on.
///
/// The disk of a guest is a text file. What a guest keeps is a line in it:
/// `rc=3` is the exit code on its disk, `broken` a guest without ssh.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

final Map<String, String> _env = Platform.environment;
final String _world = _env['WORLD']!;

void _note(String line) => File(
  '$_world/calls',
).writeAsStringSync('$line\n', mode: FileMode.append, flush: true);

/// Whether the test wants the thing with [words] in it to fail.
bool _fails(String words) {
  final fail = _env['FAKE_FAIL'] ?? '';
  return fail.isNotEmpty && words.contains(fail);
}

Future<void> main(List<String> args) async {
  final tool = args.first;
  final words = args.sublist(1);
  _note('$tool ${jsonEncode(words)}');
  if (tool == 'qemu-system-x86_64') return await _Qemu(words).run();
  if (tool == 'ssh') exit(await _ssh(words));
  exit(_fails('$tool ${words.join(' ')}') ? 1 : _small(tool, words));
}

int _small(String tool, List<String> words) {
  String after(String option) => words[words.indexOf(option) + 1];
  final mounted = File('$_world/mounted');
  switch (tool) {
    case 'scp':
      return _socket(after('-P')).existsSync() ? 0 : 1;
    case 'sudo':
      if (words.first == 'umount') mounted.deleteSync();
      if (words.contains('--bind')) mounted.createSync();
    case 'mountpoint':
      return mounted.existsSync() ? 0 : 1;
    case 'qemu-img':
      if (words.first == 'create') {
        final place = words.indexOf('-b') + 1;
        final size = words.skip(place + 2).join();
        File(
          words[place + 1],
        ).writeAsStringSync('backing file: ${words[place]}\nsize=$size\n');
      } else if (words.first == 'info') {
        stdout.write(File(words.last).readAsStringSync());
      }
    case 'xorrisofs':
      File(after('-output')).writeAsStringSync(
        [
          for (final file in words.skip(words.length - 2))
            File(file).readAsStringSync(),
        ].join(),
      );
    case 'curl':
      // The checksum is that of the text below.
      File(after('-o')).writeAsStringSync(
        words.last.endsWith('.SHA256')
            ? _fails('checksum')
                  ? 'abc  image\n'
                  : 'dd7b88df1e5cceafdb878db18c45d9d0'
                        '0551bc7d72ef5bd2d5463df4ece51651  image\n'
            : 'cloud image\n',
      );
    case 'ssh-keygen':
      final key = after('-f');
      File(key).writeAsStringSync('key\n');
      File('$key.pub').writeAsStringSync('ssh-ed25519 AAAA key\n');
  }
  return 0;
}

File _socket(String port) => File('$_world/guest.$port');

/// Takes the command to the guest behind the port; 255 when the link is cut.
Future<int> _ssh(List<String> words) async {
  final place = words.indexWhere((word) => word.endsWith('@127.0.0.1'));
  final command = words.skip(place + 1).toList();
  while (command.isNotEmpty && command.first == '-o') {
    command.removeRange(0, 2);
  }
  final Socket socket;
  try {
    socket = await Socket.connect(
      InternetAddress(
        _socket(words[words.indexOf('-p') + 1]).path,
        type: InternetAddressType.unix,
      ),
      0,
    );
  } on SocketException {
    return 255;
  }
  socket.write('${jsonEncode(command.join(' '))}\n');
  try {
    await for (final line in _linesOf(socket)) {
      final answer = jsonDecode(line) as Map<String, Object?>;
      stdout.write(answer['out']);
      await stdout.flush();
      return answer['code']! as int;
    }
  } on SocketException {
    // Cut, as below.
  }
  return 255;
}

Stream<String> _linesOf(Socket socket) =>
    utf8.decoder.bind(socket).transform(const LineSplitter());

/// What a command in the guest did: its words, its exit code, and how the
/// guest goes down after it. Without a code the link is cut before the end.
typedef _Done = ({String out, int? code, String end});

class _Qemu {
  _Qemu(this.words);

  final List<String> words;
  final List<Socket> _monitors = [];
  bool _pausesAtEnd = false;
  bool _isPaused = false;
  int _register = 0;
  List<ServerSocket> _servers = [];

  /// The alarm: seconds from the clock, AIE, RTC_EN.
  List<int> _alarm = [0, 0, 0];

  Iterable<String> _all(String option) sync* {
    for (final (place, word) in words.indexed) {
      if (word == option) yield words[place + 1];
    }
  }

  String _part(String option, String start) => _all(option)
      .expand((word) => word.split(','))
      .firstWhere((part) => part.startsWith(start), orElse: () => '')
      .replaceFirst(start, '');

  late final String _port = _part(
    '-netdev',
    'hostfwd=tcp:127.0.0.1:',
  ).replaceFirst('-:22', '');
  late final File _disk = File(_part('-drive', 'file='));
  late final String _log = _part('-chardev', 'path=');

  late final String _base = _part('-rtc', 'base=');

  /// The clock at the start; it stands still.
  late final int _clock =
      DateTime.parse(
        '${_base.isEmpty ? '2027-01-05T10:00:00' : _base}Z',
      ).millisecondsSinceEpoch ~/
      1000;

  bool _has(String line) => _disk.readAsLinesSync().contains(line);

  void _keep(String line) =>
      _disk.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);

  void _print(String line) => File(
    _log,
  ).writeAsStringSync('$line\n', mode: FileMode.append, flush: true);

  Future<ServerSocket> _serve(String path, void Function(Socket) use) async {
    final file = File(path);
    if (file.existsSync() ||
        FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound) {
      file.deleteSync();
    }
    final server = await ServerSocket.bind(
      InternetAddress(path, type: InternetAddressType.unix),
      0,
    );
    server.listen((socket) {
      socket.done.then<void>((_) {}, onError: (Object _) {}).ignore();
      use(socket);
    });
    return server;
  }

  Future<void> run() async {
    if (_env['FAKE_BOOT'] == 'dead') {
      stderr.writeln('qemu: no such machine');
      exit(1);
    }
    ProcessSignal.sigterm.watch().listen(
      (_) => _end('host-signal', guest: false),
    );
    for (final word in _all('-pidfile')) {
      File(word).writeAsStringSync('$pid\n');
    }
    _print('Linux boots');
    for (final word in _all('-qmp').toList().reversed) {
      await _serve(word.split(',').first.replaceFirst('unix:', ''), _monitor);
    }
    for (final word in _all('-chardev')) {
      if (!word.startsWith('socket')) continue;
      final path = word
          .split(',')
          .firstWhere((part) => part.startsWith('path='));
      await _serve(path.substring(5), _console);
    }
    final isMute =
        _env['FAKE_BOOT'] == 'mute' || _has('broken') || _has('dead');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!isMute) _servers = [await _serve(_socket(_port).path, _sshd)];
  }

  void _sshd(Socket socket) => _linesOf(socket).listen((line) async {
    final done = _do(jsonDecode(line) as String);
    final code = done.code;
    if (code != null) {
      socket.writeln(jsonEncode({'out': done.out, 'code': code}));
      await socket.flush();
    }
    await _down(done.end, const Duration(milliseconds: 300));
    // ssh gives up on a guest that is silent.
    if (code == null && !_pausesAtEnd) socket.destroy();
  }, onError: (Object _) {});

  static final RegExp _typed = RegExp(
    r'^echo (VMBOXS\w+); (.*); echo RC=\$\?; echo (VMBOXE\w+)$',
  );

  void _console(Socket socket) => _linesOf(socket).listen((line) async {
    if (_has('dead') || _env['FAKE_BOOT'] == 'mute') return;
    final typed = _typed.firstMatch(line);
    if (typed == null) {
      socket.write('\r\n\x1b[0;1m[root@vmbox ~]# ');
      return;
    }
    _note('console ${typed[2]}');
    final done = _do(typed[2]!);
    final said = done.out.replaceAll('\n', '\r\n');
    socket.write(
      '$line\r\n${typed[1]}\r\n\x1b]3008;start=1\x07$said'
      'RC=${done.code}\r\n${typed[3]}\r\n[root@vmbox ~]# ',
    );
    await _down(done.end, const Duration(milliseconds: 500));
  }, onError: (Object _) {});

  static final RegExp _run = RegExp(
    r'\{ (.*?) ?; \} ; echo \$\? (\| sudo tee|>) /var/tmp/vmbox\.rc',
    dotAll: true,
  );

  /// Does what [command] says; a fake guest knows these few only.
  _Done _do(String command) {
    _Done done(int? code, {String out = '', String end = ''}) =>
        (out: out, code: code, end: end);
    final wrapped = _run.firstMatch(command);
    if (wrapped != null) {
      final inner = _plainly(wrapped[1]!.split(' '));
      final kept = inner.kept;
      if (kept != null) _keep('rc=$kept');
      return inner.done;
    }
    if (_fails(command)) return done(7, out: 'failed\n');
    if (command.startsWith('cat /var/tmp/vmbox.rc')) {
      final codes = _disk.readAsLinesSync().where((l) => l.startsWith('rc='));
      return codes.isEmpty
          ? done(1)
          : done(0, out: '${codes.last.substring(3)}\n');
    }
    if (command.startsWith('arm ')) {
      final parts = command.split(' ');
      _alarm = parts.sublist(1, 4).map(int.parse).toList();
      return done(null, end: parts[4]);
    }
    if (command.contains('vmbox-hibernate-setup.sh')) _keep('hibernates');
    if (command.contains('desktop-lightdm.sh')) _keep('lightdm');
    return switch (command) {
      'date +%s' => done(0, out: '${_clock + (_has('late') ? -99 : 3)}\n'),
      'sudo systemctl poweroff' => done(null, end: 'off'),
      'sudo systemctl reboot' => done(null, end: 'reset'),
      _ when command.startsWith('grep -q "resume_offset') => done(
        _has('hibernates') ? 0 : 1,
      ),
      _ when command.endsWith('CanHibernate') => done(0, out: 's "yes"\n'),
      _ when command.contains('is-active lightdm') => done(
        0,
        out: _has('lightdm') ? 'active disabled :0' : 'failed - none',
      ),
      _ when command.contains('rev-parse') => done(0, out: 'abc1234\n'),
      _ when command.contains('growpart') => done(0, out: '/dev/vda3 30G\n'),
      '' => done(0, out: 'a shell\n'),
      _ => done(0),
    };
  }

  /// The command of a `vm run`, and the exit code that the disk keeps.
  ({_Done done, int? kept}) _plainly(List<String> words) {
    final number = words.length > 1 ? int.tryParse(words[1]) ?? 0 : 0;
    ({_Done done, int? kept}) did(
      int? code, {
      int? kept,
      String out = '',
      String end = '',
    }) => (done: (out: out, code: code, end: end), kept: kept);
    switch (words.first) {
      case 'echo':
        return did(0, kept: 0, out: '${words.skip(1).join(' ')}\n');
      case 'code':
        return did(0, kept: number);
      case 'exit':
        return did(number);
      case 'later':
        return did(0, kept: number, end: 'later');
      case 'brick':
        _keep(words[2]);
        return did(null, kept: number, end: 'off');
      case 'keep':
        _keep(words[1]);
        return did(0, kept: 0);
      case 'cut':
        return did(null);
      case final end:
        return did(null, kept: words.length > 1 ? number : null, end: end);
    }
  }

  Future<void> _down(String end, Duration wait) async {
    if (end.isEmpty) return;
    for (final server in _servers) {
      await server.close();
    }
    if (_socket(_port).existsSync() ||
        FileSystemEntity.typeSync(_socket(_port).path) !=
            FileSystemEntityType.notFound) {
      _socket(_port).deleteSync();
    }
    await Future<void>.delayed(wait);
    switch (end) {
      case 'kill':
        exit(9);
      case 'panic':
        _isPaused = true;
        _tell('GUEST_PANICKED', {'action': 'pause'});
        return;
      case 'dirty':
        return await _end('guest-shutdown');
      case 'reset':
        _print('reboot: Restarting system');
        return await _end('guest-reset');
      case 'hib':
        _tell('SUSPEND_DISK');
        return await _end('guest-shutdown');
    }
    if (end == 'later') {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    _print('systemd-shutdown: bye');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    _print('[  9.1] reboot: Power down');
    await _end('guest-shutdown');
  }

  void _tell(String event, [Map<String, Object?>? data]) {
    final line = jsonEncode({
      'timestamp': {'seconds': 1, 'microseconds': 2},
      'event': event,
      'data': ?data,
    });
    for (final monitor in _monitors) {
      monitor.write('$line\r\n');
    }
  }

  Future<void> _end(String reason, {bool guest = true}) async {
    _tell('SHUTDOWN', {'guest': guest, 'reason': reason});
    if (_pausesAtEnd && guest) {
      _isPaused = true;
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
    exit(0);
  }

  void _monitor(Socket socket) {
    socket.write('{"QMP": {"version": {}, "capabilities": []}}\r\n');
    _linesOf(socket).listen((line) {
      final message = jsonDecode(line) as Map<String, Object?>;
      final command = message['execute']! as String;
      final words = message['arguments'] as Map<String, Object?>? ?? {};
      if (_fails('qmp $command')) {
        socket.write('{"error": {"class": "X", "desc": "no $command"}}\r\n');
        return;
      }
      final answer = _answer(command, words);
      if (command == 'qmp_capabilities') {
        _monitors.add(socket);
      } else {
        _note('qmp $command ${jsonEncode(words)}');
      }
      socket.write('${jsonEncode({'return': answer})}\r\n');
      if (command == 'quit') {
        unawaited(_end('host-qmp-quit', guest: false));
      }
    }, onError: (Object _) {});
  }

  Object _answer(String command, Map<String, Object?> words) {
    switch (command) {
      case 'set-action':
        _pausesAtEnd = words['shutdown'] == 'pause';
      case 'screendump':
        File(words['filename']! as String).writeAsStringSync('picture');
      case 'query-status':
        return {'running': !_isPaused, 'status': 'x'};
      case 'qom-get':
        final now = _time(0);
        return {
          ...{'tm_year': now.year - 1900, 'tm_mon': now.month - 1},
          ...{'tm_mday': now.day, 'tm_hour': now.hour},
          ...{'tm_min': now.minute, 'tm_sec': now.second},
        };
      case 'human-monitor-command':
        return _port70(words['command-line']! as String);
    }
    return <String, Object?>{};
  }

  DateTime _time(int after) =>
      DateTime.fromMillisecondsSinceEpoch((_clock + after) * 1000, isUtc: true);

  String _port70(String line) {
    final parts = line.split(' ');
    if (parts.first == 'o') {
      _register = int.parse(parts.last);
      return '';
    }
    final [lead, isOn, canWake] = _alarm;
    final at = _time(lead);
    int bcd(int number) => number ~/ 10 * 16 + number % 10;
    final value = parts.last == '0x71'
        ? switch (_register) {
            1 => bcd(at.second),
            3 => bcd(at.minute),
            5 => bcd(at.hour),
            _ => 2 + isOn * 0x20,
          }
        : canWake * 0x400;
    return 'port[${parts.last}] = 0x${value.toRadixString(16)}\r\n';
  }
}
