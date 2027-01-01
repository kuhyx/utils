import 'dart:io';

/// The MCP server of the todo app on this machine.
const String _server = 'http://127.0.0.1:8735/mcp';

/// Port 9 refuses connections, so a test that forgets its own client fails
/// instead of reaching the live todo app.
const String _deadServer = 'http://127.0.0.1:9/mcp';

/// Where the inbox finds the games, its token, its lock and its units.
class Paths {
  /// The real places of the user.
  factory Paths.ofUser() {
    final home = Platform.environment['HOME']!;
    return Paths._(
      data: Directory('$home/data'),
      token: File('$home/.config/feedback-inbox/token'),
      lock: File('$home/.local/share/feedback-inbox/lock'),
      units: Directory('$home/.config/systemd/user'),
      sources: Directory('$home/src'),
      server: _server,
    );
  }

  /// A place below [root] that cannot reach the live todo app.
  Paths.under(Directory root)
    : this._(
        data: Directory('${root.path}/data'),
        token: File('${root.path}/token'),
        lock: File('${root.path}/state/lock'),
        units: Directory('${root.path}/units'),
        sources: Directory('${root.path}/src'),
        server: _deadServer,
      );

  const Paths._({
    required this.data,
    required this.token,
    required this.lock,
    required this.units,
    required this.sources,
    required this.server,
  });

  /// Holds the `<repo>_binaries` folders.
  final Directory data;

  /// What lets the inbox into the todo app.
  final File token;

  /// Held by a run, so that two never import the same bundle.
  final File lock;

  /// The systemd units of the user.
  final Directory units;

  /// The checkouts: the origin of `<sources>/<repo>` names the GitHub repo.
  final Directory sources;

  /// The address of the todo app.
  final String server;
}
