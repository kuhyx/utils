/// Paths, settings and the notes of a sandbox (lib/common.sh of the twin).
library;

import 'dart:convert';
import 'dart:io';

import 'package:vmbox/src/tools.dart';

/// The line the kernel prints last on a complete poweroff.
const String poweroffMarker = 'reboot: Power down';

/// What the environment says, and the paths that follow from it.
class Settings {
  /// The settings of [env].
  Settings(this.env);

  /// The environment, with the changes of [change].
  final Map<String, String> env;

  /// These settings with [changes] on top.
  Settings change(Map<String, String> changes) =>
      Settings({...env, ...changes});

  /// The variable [name]; an empty one counts as not set, as `${x:-}` does.
  String? get(String name) {
    final value = env[name];
    return value == null || value.isEmpty ? null : value;
  }

  /// The number in the variable [name], or [other].
  int number(String name, int other) => int.tryParse(get(name) ?? '') ?? other;

  /// The folder `vmbox/` of the repo, with `guest/` and `profiles/`.
  late final String root =
      get('VMBOX_DART_ROOT') ?? '${Directory.current.parent.path}/vmbox';

  /// The scripts that run in the guest.
  String get guestDir => '$root/guest';

  /// The disk images and sockets. Outside the repo: they take gigabytes.
  late final String state =
      get('VMBOX_HOME') ?? '${env['HOME']}/.local/share/vmbox';

  /// The folder of the base image.
  String get baseDir => '$state/base';

  /// The folder of the sandboxes.
  String get vmsDir => '$state/vms';

  /// The sealed base image.
  String get baseImage => '$baseDir/base.qcow2';

  /// Its checksum.
  String get baseSum => '$baseDir/base.qcow2.sha256';

  /// The key for the guests. It is never a real key of the user.
  String get sshKey => '$baseDir/id_ed25519';

  /// The folder that guests see, read-only.
  String get share => get('VMBOX_SHARE') ?? '$state/share';

  /// The ssh port of a sandbox is this and its index.
  int get sshPortBase => number('VMBOX_SSH_PORT_BASE', 2300);

  /// The UDP port for links between two sandboxes is this and the index.
  int get hubPort => number('VMBOX_HUB_PORT', 12345);

  /// The subnet of those links.
  String get guestSubnet => get('VMBOX_GUEST_SUBNET') ?? '10.77.0';

  /// The user in the guest.
  String get guestUser => get('VMBOX_GUEST_USER') ?? 'arch';
}

final RegExp _name = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,31}$');

/// Whether [name] may be the name of a sandbox or a profile.
bool isPlainName(String name) => _name.hasMatch(name);

/// One sandbox: a folder with a disk, notes, logs and sockets.
class Box {
  /// The sandbox [name], there or not.
  Box(this.settings, this.name);

  /// The sandbox that the first of [args] names; a bad name ends the program.
  static Future<Box> named(Settings settings, List<String> args) async {
    final name = args.isEmpty ? '' : args.first;
    if (name.isEmpty) await die('vm name is required');
    if (!isPlainName(name)) {
      await die(
        "invalid vm name '$name' "
        '(allowed: alphanumeric, _ and -, max 32 chars)',
      );
    }
    return Box(settings, name);
  }

  /// Like [named], and the sandbox must be there.
  static Future<Box> existing(Settings settings, List<String> args) async {
    final box = await named(settings, args);
    await box.require();
    return box;
  }

  /// The settings.
  final Settings settings;

  /// Its name.
  final String name;

  /// Its folder.
  String get dir => '${settings.vmsDir}/$name';

  /// Its disk.
  String get overlay => '$dir/overlay.qcow2';

  /// Its notes, a line `key=value` each.
  String get meta => '$dir/meta';

  /// The QMP socket of the recorder, which serves one client at a time.
  String get qmp => '$dir/qmp.sock';

  /// The QMP socket for everything else.
  String get control => '$dir/qmp.sock.ctl';

  /// The serial console. It works when sshd does not, and through a poweroff.
  String get console => '$dir/console.sock';

  /// The QMP events.
  String get events => '$dir/events.jsonl';

  /// The file with the process number of qemu.
  String get pidFile => '$dir/vm.pid';

  /// Its UEFI memory. It lasts: systemd keeps the place to resume from there.
  String get efiVars => '$dir/efivars.fd';

  /// The serial log of boot [number]; each boot has its own.
  String serial(int number) => '$dir/serial.$number.log';

  /// Whether its folder is there.
  bool get exists => Directory(dir).existsSync();

  /// Ends the program if it is not there.
  Future<void> require() async {
    if (!exists) {
      await die("no such vm: '$name' (create it with: vm new $name)");
    }
  }

  /// The note [key]; null if there is none.
  String? get(String key) => valueIn(meta, key);

  /// Writes the note [key].
  Future<void> set(String key, String value) async {
    if (value.contains('\n')) {
      await die("meta value for '$key' must be single-line");
    }
    final file = File(meta);
    final lines = [
      if (file.existsSync())
        for (final line in linesOf(file.readAsStringSync()))
          if (!line.startsWith('$key=')) line,
      '$key=$value',
    ];
    File('$meta.tmp')
      ..writeAsStringSync(lines.map((line) => '$line\n').join())
      ..renameSync(meta);
  }

  static final RegExp _serialName = RegExp(r'/serial\.([0-9]+)\.log$');

  /// The serial logs, old ones too.
  List<File> get serials => [
    for (final entry in Directory(dir).listSync())
      if (entry is File && RegExp(r'/serial\..*\.log$').hasMatch(entry.path))
        entry,
  ];

  /// The number after that of the newest serial log.
  int nextSerial() {
    var next = 0;
    for (final file in serials) {
      final match = _serialName.firstMatch(file.path);
      if (match == null) continue;
      final number = int.parse(match[1]!);
      if (number >= next) next = number + 1;
    }
    return next;
  }

  /// The process number in the pid file.
  int? get qemuPid {
    try {
      return int.tryParse(File(pidFile).readAsStringSync().trim());
    } on FileSystemException {
      return null;
    }
  }

  /// The words that process was started with.
  List<String> get command {
    try {
      return latin1
          .decode(File('/proc/$qemuPid/cmdline').readAsBytesSync())
          .split('\x00');
    } on FileSystemException {
      return const [];
    }
  }

  /// Whether its qemu runs. An old pid file is normal: a guest that powers
  /// itself off leaves one.
  bool get isRunning =>
      qemuPid != null && command.any((word) => word.contains('vmbox-$name'));
}

/// The lines of [text]; a line end at the end makes no empty line.
List<String> linesOf(String text) {
  final lines = text.split('\n');
  if (lines.last.isEmpty) lines.removeLast();
  return lines;
}

/// The value of the first line `key=value` in the file at [path], or null.
String? valueIn(String path, String key) {
  try {
    for (final line in linesOf(File(path).readAsStringSync())) {
      if (line.startsWith('$key=')) return line.substring(key.length + 1);
    }
  } on FileSystemException {
    // No file: no value.
  }
  return null;
}

/// Ends the program if a program of the host is missing.
Future<void> requireHost(Settings settings) async {
  final missing = [
    for (final (program, package) in const [
      ('qemu-system-x86_64', 'qemu-base'),
      ('qemu-img', 'qemu-img'),
      ('xorrisofs', 'libisoburn'),
    ])
      if (!hasProgram(program, settings.env)) package,
  ];
  if (missing.isNotEmpty) {
    await die(
      'missing host dependencies: ${missing.join(' ')} '
      '-- run: ${settings.root}/install.sh',
    );
  }
}
