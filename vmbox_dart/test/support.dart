/// A made-up host for `vm`: fake programs, and a guest that is one of them.
library;

import 'dart:convert';
import 'dart:io';

/// The folder `vmbox/` of the repo, the shell twin.
final String vmbox = '${Directory.current.parent.path}/vmbox';

/// The compiled programs of one test run.
typedef Programs = ({String vm, String fake});

/// Compiles `vm` and the fake host into [folder].
Future<Programs> compile(Directory folder) async {
  final programs = (vm: '${folder.path}/vm', fake: '${folder.path}/fake');
  await _compile('bin/vm.dart', programs.vm);
  await _compile('test/fakes/fake.dart', programs.fake);
  return programs;
}

Future<void> _compile(String source, String exe) async {
  for (;;) {
    final done = await Process.run('dart', [
      ...['compile', 'exe', source, '-o', exe],
    ]);
    if (done.exitCode == 0 && File(exe).existsSync()) return;
    // The build lock of this PC lets one compile in at a time.
    final words = '${done.stdout}${done.stderr}';
    if (!words.contains('buildlock: queued')) throw StateError(words);
  }
}

const List<String> _tools = [
  ...['qemu-system-x86_64', 'qemu-img', 'xorrisofs', 'ssh', 'scp', 'sudo'],
  ...['mountpoint', 'curl', 'ssh-keygen', 'systemd-run'],
];

/// The checksum of [text] as `sha256sum` prints it.
String checksum(String text) =>
    (Process.runSync('sh', [
              '-c',
              r'printf %s "$1" | sha256sum',
              'sh',
              text,
            ]).stdout
            as String)
        .split(' ')
        .first;

/// The base image of a world.
const String baseText = 'the base image';

/// What one call did. Times and the folder of the world are taken out.
typedef Done = ({int code, String out, String err, String calls});

/// One made-up host that runs the shell `vm` or the Dart one.
class World {
  /// A new world in [home], a short path: a socket has room for 108 letters.
  World(this.home, this.programs, {required this.isDart}) {
    for (final folder in ['fakes', 'box/base', 'box/vms', 'pkg', 'work']) {
      Directory('$home/$folder').createSync(recursive: true);
    }
    for (final tool in _tools) {
      Link(
        '$home/fakes/$tool',
      ).createSync('${Directory.current.path}/test/fakes/tool.sh');
    }
    write('box/base/base.qcow2', baseText);
    write('box/base/base.qcow2.sha256', '${_baseSum ??= checksum(baseText)}\n');
    write('box/base/id_ed25519', 'key\n');
    write('box/base/id_ed25519.pub', 'ssh-ed25519 AAAA key\n');
    write('code.fd', 'uefi code');
    write('vars.fd', 'uefi memory');
    write(
      'firmware.json',
      jsonEncode({
        'mapping': {
          'executable': {'filename': '$home/code.fd'},
          'nvram-template': {'filename': '$home/vars.fd'},
        },
      }),
    );
  }

  static String? _baseSum;

  /// Its folder.
  final String home;

  /// The compiled programs.
  final Programs programs;

  /// Whether the Dart `vm` runs here.
  final bool isDart;

  /// A file of this world.
  File file(String path) => File('$home/$path');

  /// Writes [text] to the file at [path] of this world.
  void write(String path, String text) => file(path)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// Runs `vm` with [args]; `@` in them is the folder of this world.
  Future<Done> run(
    List<String> args, {
    Map<String, String> environment = const {},
  }) async {
    // To files: a machine in the background may hold a pipe open.
    final process = await Process.start(
      'sh',
      [
        ...['-c', r'out=$1; shift; exec "$@" >"$out" 2>"$out.err" </dev/null'],
        ...['sh', '$home/said'],
        if (isDart) programs.vm else '$vmbox/bin/vm',
        for (final arg in args) arg.replaceAll('@', home),
      ],
      workingDirectory: '$home/work',
      includeParentEnvironment: false,
      environment: {
        'PATH': '$home/fakes:/usr/bin:/bin',
        'HOME': home,
        'LC_ALL': 'C',
        'TZ': 'Europe/Warsaw',
        'TMPDIR': home,
        'WORLD': home,
        'FAKE': programs.fake,
        'UTILS_GATE': 'python',
        'VMBOX_DART_ROOT': vmbox,
        'VMBOX_HOME': '$home/box',
        'VMBOX_OVMF_DESCRIPTOR': '$home/firmware.json',
        'VMBOX_HOST_PKG_CACHE': '$home/pkg',
        'VMBOX_SETTLE_GRACE': '1',
        'VMBOX_RECOVER_SSH_TIMEOUT': '4',
        'VMBOX_RECOVER_SERIAL_TIMEOUT': '3',
        'VMBOX_SERIAL_PROMPT_TIMEOUT': '3',
        for (final MapEntry(:key, :value) in environment.entries)
          key: value.replaceAll('@', home),
      },
    );
    final code = await process.exitCode;
    final calls = file('calls');
    final done = (
      code: code,
      out: _plain(file('said').readAsStringSync()),
      err: _plain(file('said.err').readAsStringSync()),
      calls: calls.existsSync() ? _once(_plain(calls.readAsStringSync())) : '',
    );
    if (calls.existsSync()) calls.deleteSync();
    return done;
  }

  /// [text] with each line that comes again right after itself only once: how
  /// often a wait asks depends on the speed of this PC. So does whether the
  /// first `ssh` is there before the machine, which starts in the background:
  /// the machine goes first.
  String _once(String text) {
    final lines = <String>[];
    for (final line in text.replaceAll(RegExp(' {2,}'), ' ').split('\n')) {
      if (line.startsWith('qemu-system')) {
        var at = lines.length;
        while (at > 0 && lines[at - 1].startsWith('ssh ')) {
          at--;
        }
        lines.insert(at, line);
        continue;
      }
      if (lines.isEmpty || lines.last != line) lines.add(line);
    }
    return lines.join('\n');
  }

  /// Every file that `vm` or a guest may have changed.
  Map<String, String> files() => {
    for (final entry in Directory('$home/box').listSync(recursive: true))
      entry.path.substring(home.length + 1): switch (entry) {
        File() when entry.path.endsWith('/vm.pid') => 'a number',
        File() when entry.statSync().type == FileSystemEntityType.file =>
          '${entry.statSync().modeString()} '
              '${_plain(entry.readAsStringSync())}',
        _ => '${entry.statSync().type}',
      },
  };

  /// Ends the machines that still run here.
  Future<void> close() async {
    final found = Process.runSync('pgrep', ['-f', '--', '$home/']).stdout;
    for (final word in (found as String).split('\n')) {
      final number = int.tryParse(word);
      if (number == null) continue;
      try {
        final words = latin1
            .decode(File('/proc/$number/cmdline').readAsBytesSync())
            .split('\x00');
        if (words.first == programs.fake) {
          Process.killPid(number, ProcessSignal.sigkill);
        }
      } on FileSystemException {
        // Gone.
      }
    }
  }

  String _plain(String text) => text
      .replaceAll(home, '@')
      .replaceAll(
        RegExp(r'\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d[+-]\d\d:\d\d'),
        '<time>',
      )
      .replaceAll(RegExp(r'"timestamp": \{[^}]*\}'), '<time>')
      .replaceAll(RegExp(r'(vmbox-build|tmp)\.\w+'), '<work>')
      .replaceAllMapped(
        RegExp(
          '(RTCWAKE (?:waited_real_s|back_after_real_s)=|after |PHASE '
          r'[\w-]+: )\d+(?=s?\n)',
        ),
        (match) => '${match[1]}<seconds>',
      );
}
