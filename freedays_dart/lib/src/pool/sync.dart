import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:freedays/src/pool/pool.dart';

/// No server can be used now: no setup, no network, or a refused login.
class SyncUnavailableException implements Exception {
  /// Says why in [message].
  SyncUnavailableException(this.message);

  /// The reason, for the person at the terminal.
  final String message;

  @override
  String toString() => message;
}

/// Carries a pool between the devices of one person.
///
/// No gate waits for this: a gate reads the local file, so without a network
/// the pool gets old, and no lock hangs.
extension PoolSync on DayPool {
  /// Pulls, merges and pushes the pool once, and returns the merged pool.
  ///
  /// It throws a [SyncUnavailableException] when the server cannot be used.
  Future<Log> sync({RemoteStore? client}) async {
    final remote = client ?? await _signIn();
    try {
      return await _sync(remote);
    } on RemoteSyncError catch (error) {
      throw SyncUnavailableException(
        '$kind sync could not reach the remote: ${error.message}',
      );
    } finally {
      if (client == null) remote.close();
    }
  }

  /// Syncs for a timer: every failure is false, and only a real bug is logged.
  Future<bool> syncQuietly({RemoteStore? client}) async {
    try {
      await sync(client: client);
      return true;
    } on SyncUnavailableException {
      // Offline or not set up: normal on a laptop, so it stays silent.
      return false;
    } on Object catch (error, trace) {
      log('$kind sync failed unexpectedly: $error\n$trace');
      return false;
    }
  }

  Future<RemoteStore> _signIn() async {
    try {
      return await firebaseClientForApp(app);
    } on ConfigException catch (error) {
      throw SyncUnavailableException(
        '$kind sync is not configured on this machine: ${error.message}',
      );
    } on FirebaseAuthError catch (error) {
      throw SyncUnavailableException(
        '$kind sync credentials were rejected: ${error.message}',
      );
    } on RemoteSyncError catch (error) {
      throw SyncUnavailableException(
        '$kind sync could not reach the remote: ${error.message}',
      );
    }
  }

  Future<Log> _sync(RemoteStore remote) async {
    final prefix = '$app-sync/devices';
    final node = await actorId();
    final local = await _usablePool() ?? await _startAgain(remote, node);
    final merged = await syncLog(
      client: remote,
      deviceId: node,
      pathPrefix: prefix,
      localLog: local,
      encode: logToJson,
      decode: logFromJson,
      filename: fileName,
      commitMessage: '$app: update pool',
      stateStore: PersistedSyncStateStore(
        FileLogPersistence(file('sync_state.json')),
      ),
    );
    // A day may have been marked while the network was slow.
    final result = mergeLogs(await _usablePool() ?? {}, merged);
    await write(result);
    return result;
  }

  /// The local pool, or null when it is missing or broken.
  Future<Log?> _usablePool() async {
    if (!file(fileName).existsSync()) return null;
    try {
      return await readStrict();
    } on UnreadablePoolException catch (error) {
      log('$error');
      return null;
    }
  }

  /// The pool to sync from when the local one is lost.
  ///
  /// `sync_state.json` says which peers are in the local pool already. Without
  /// that pool it is wrong and would hide them, so it goes too. What this
  /// device pushed before comes back from its own remote copy: else an almost
  /// empty pool would replace the last copy of its days.
  Future<Log> _startAgain(RemoteStore remote, String node) async {
    final own = await remote.getFileText('$app-sync/devices/$node/$fileName');
    var mine = <String, Record>{};
    if (own != null) {
      try {
        mine = logFromJson(own);
      } on Object catch (error) {
        log('the remote $kind pool of this device is broken: $error');
      }
    }
    final state = file('sync_state.json');
    if (state.existsSync()) await state.delete();
    final pool = file(fileName);
    if (pool.existsSync()) await pool.rename('${pool.path}.broken');
    return mine;
  }
}
