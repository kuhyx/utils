/// What the tests of this package share.
library;

import 'dart:io';

/// The Python that has all that the twin needs.
const String pythonPath = '/usr/bin/python3';

/// Where the Python twin is.
final Map<String, String> pythonModules = {
  'PYTHONPATH': '${Directory.current.parent.path}/game_recording',
  'PYTHONDONTWRITEBYTECODE': '1',
};

/// Compiles the made-up game of the tests to [path].
Future<void> compileTwin(String path) async {
  final made = await Process.run('dart', [
    ...['compile', 'exe', 'test/twin_program.dart', '-o', path],
  ]);
  if (made.exitCode != 0) throw StateError('${made.stdout}${made.stderr}');
}

/// Makes the folder [bin]: [programs] has a name and its file in `fakes/`. It
/// is the whole `PATH` of a test, so no test can reach the real screen; of the
/// real programs it has only the few that start the others.
void fakePrograms(String bin, Map<String, String> programs) {
  Directory(bin).createSync(recursive: true);
  for (final name in ['cat', 'env', 'nice', 'setsid', 'sh']) {
    Link('$bin/$name').createSync('/usr/bin/$name');
  }
  final fakes = '${Directory.current.path}/test/fakes';
  programs.forEach((name, file) {
    Link('$bin/$name').createSync('$fakes/$file');
  });
}

/// Every file below [world] with its text, the folder itself named `ROOT`.
/// Python tells ffprobe twice that it wants JSON.
Map<String, String> filesOf(Directory world) => {
  for (final file in world.listSync(recursive: true))
    if (file is File)
      file.path.substring(world.path.length): file
          .readAsStringSync()
          .replaceAll(world.path, 'ROOT')
          .replaceAll('duration_time> <-of> <json>', 'duration_time>'),
};

/// The lines that are not the same in the files of [got] and [expected].
List<String> unlike(Directory got, Directory expected) {
  final (ours, theirs) = (filesOf(got), filesOf(expected));
  return [
    for (final name in {...ours.keys, ...theirs.keys})
      if (ours[name] != theirs[name]) ...[
        name,
        for (final (sign, one, other) in [
          ('+', ours[name], theirs[name]),
          ('-', theirs[name], ours[name]),
        ])
          for (final line in (one ?? 'no file').split('\n'))
            if (!(other ?? '').split('\n').contains(line)) '$sign $line',
      ],
  ];
}
