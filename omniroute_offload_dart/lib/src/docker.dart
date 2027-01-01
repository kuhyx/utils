import 'dart:io';

import 'package:omniroute_offload/src/gateway.dart';
import 'package:omniroute_offload/src/process.dart';

const String _stopSeconds = '40';
const int _keptBackups = 4;

/// A docker command failed.
class DockerException implements Exception {
  /// Says [why].
  const DockerException(this.why);

  /// What docker said.
  final String why;

  @override
  String toString() => why;
}

/// What docker does to one gateway.
extension Docker on Gateway {
  Future<String> _docker(
    List<String> arguments, {
    Duration limit = const Duration(minutes: 2),
  }) async {
    final said = await run(
      'docker',
      arguments,
      environment: environment,
      limit: limit,
    );
    if (said.code == 0) return said.out;
    throw DockerException('docker ${arguments.first} failed: ${said.err}');
  }

  /// `running`, `exited` and so on; null if there is no container.
  Future<String?> status() async {
    try {
      return await _docker(['inspect', '-f', '{{.State.Status}}', name]);
    } on DockerException {
      return null;
    }
  }

  /// Puts a container with [image] in place of the old one, on the same volume
  /// and port.
  Future<void> recreate(String image) async {
    final password = secret('admin_password');
    await run(
      'docker',
      ['rm', '-f', name],
      environment: environment,
      limit: const Duration(seconds: 90),
    );
    await _docker([
      ...['run', '-d', '--name', name, '--restart', 'unless-stopped'],
      ...['--stop-timeout', _stopSeconds],
      ...['-e', 'OMNIROUTE_MEMORY_MB=8192', '--memory=10g'],
      ...['-e', 'INITIAL_PASSWORD=$password'],
      ...['--network', 'host', '-e', 'OMNIROUTE_HOSTNAME=127.0.0.1'],
      ...['-e', 'PORT=$port', '-v', '$volume:/app/data', image],
    ]);
  }

  /// Starts it again, also when it is stopped.
  Future<void> restart() => _docker(['restart', '-t', _stopSeconds, name]);

  /// Stops it.
  Future<void> stop() => _docker(['stop', '-t', _stopSeconds, name]);

  /// Gets [image] from the hub.
  Future<void> pull(String image) =>
      _docker(['pull', '-q', image], limit: const Duration(minutes: 15));

  /// Packs its data into a new file, while it is stopped, and returns the file.
  /// Only the last few are kept.
  Future<File> backup() async {
    backups.createSync(recursive: true);
    await run('chmod', ['700', backups.path], environment: environment);
    final at = clock().toLocal().toIso8601String().substring(0, 19);
    final stamp = at.replaceAll(RegExp('[-:]'), '').replaceFirst('T', '-');
    final file = File('${backups.path}/$stamp-${tagOf(image)}.tar.gz');
    await stop();
    try {
      await _copyInto(file);
    } finally {
      await _docker(['start', name]);
    }
    final all = [
      for (final entry in backups.listSync())
        if (entry.path.endsWith('.tar.gz')) entry.path,
    ]..sort();
    for (final old in all.take(
      all.length - _keptBackups.clamp(0, all.length),
    )) {
      File(old).deleteSync();
    }
    return file;
  }

  Future<void> _copyInto(File file) async {
    // It holds API keys: closed to others before anything is in it.
    file.writeAsBytesSync(const []);
    await run('chmod', ['600', file.path], environment: environment);
    try {
      final copy = await Process.start('docker', [
        'cp',
        '$name:/app/data',
        '-',
      ], environment: environment);
      final why = copy.stderr.transform(systemEncoding.decoder).join();
      await copy.stdout
          .transform(gzip.encoder)
          .pipe(file.openWrite(mode: FileMode.append));
      if (await copy.exitCode != 0) {
        throw DockerException('docker cp failed: ${(await why).trim()}');
      }
    } on Exception {
      // Half a backup would push a whole one out.
      file.deleteSync();
      rethrow;
    }
  }

  /// Puts the data of the backup [file] in place of what is in the volume. The
  /// container must be stopped.
  Future<void> restore(String image, File file) async {
    final said = await run(
      'docker',
      [
        ...['run', '--rm', '-i', '--user', '0', '-v', '$volume:/app/data'],
        ...['--entrypoint', 'sh', image, '-c'],
        'find /app/data -mindepth 1 -delete && tar -xz -C /app',
      ],
      environment: environment,
      limit: const Duration(minutes: 5),
      input: file.openRead(),
    );
    if (said.code != 0) throw DockerException('restore failed: ${said.err}');
  }
}
