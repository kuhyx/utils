import 'dart:convert';

import 'package:omniroute_offload/src/api.dart';
import 'package:omniroute_offload/src/gateway.dart';
import 'package:omniroute_offload/src/notify.dart';
import 'package:python_compat/lock.dart';
import 'package:python_compat/python_compat.dart';

const int _minPrompt = 16000;
const double _minTetris = 0.85;

/// OmniRoute caps the input of a combo at the limit of its smallest member. A
/// board turn once sent 35k tokens and grew, so one 32k member failed every
/// turn (T2628); since T2631 the turns fit a 32k window, so 32k is in again.
const int _minContext = 32000;

/// The marks of a login that is gone: kuhy has to connect it again.
const Set<Object?> _gone = {'expired', 'unauthorized'};

/// The logins seen dead, by provider, with the time they were first seen so.
const String _deadLogins = 'dead_logins.json';

/// Whether the login of [connection] is gone, by the marks that OmniRoute does
/// not take back.
///
/// It sets `testStatus` back from `expired` now and then; a sync then took the
/// dead kilo-gateway back, and its next request answered 401 (2026-11-29). An
/// `unauthorized` error newer than the last success, and keys that are all
/// `invalid`, stay until kuhy connects it again.
bool isLoggedOut(Map<String, Object?> connection) {
  if (_gone.contains(connection['testStatus'])) return true;
  final keys = keysOf(connection);
  if (keys.isNotEmpty &&
      keys.every((key) => key is Map && key['status'] == 'invalid')) {
    return true;
  }
  String text(Object? value) => pythonTruthOf(value) ? pythonStrOf(value) : '';
  final failed = text(connection['lastErrorAt']);
  return _gone.contains(connection['lastErrorType']) &&
      failed.isNotEmpty &&
      keys.whereType<Map<String, Object?>>().every(
        (key) => failed.compareTo(text(key['lastSuccess'])) > 0,
      );
}

/// The providers of [connections] with none that is active and logged in.
Set<String> deadProviders(List<Map<String, Object?>> connections) {
  String provider(Map<String, Object?> connection) =>
      pythonStrOf(connection['provider']);
  return {...connections.map(provider)}..removeAll([
    for (final connection in connections)
      if (pythonTruthOf(connection['isActive']) && !isLoggedOut(connection))
        provider(connection),
  ]);
}

/// The `free-best` combo of a gateway: a priority chain over the models that
/// the benchmark ranked.
///
/// A provider whose login is gone is left out: OmniRoute hands its 401 to the
/// caller in place of the answer of the next model (a kilo-gateway login that
/// expired on 2026-11-29 failed a third of the board's free turns).
extension FreeBest on Gateway {
  /// The models of the ranking that can do agent work, the best first, without
  /// the providers in [dead].
  ///
  /// The input limit of a model is the smaller of the measured one and that in
  /// [contexts]; it must reach [floor].
  List<String> rankedModels({
    Set<String> dead = const {},
    Map<String, int> contexts = const {},
    int floor = _minPrompt,
  }) {
    final lines = const LineSplitter().convert(order.readAsStringSync());
    if (lines.isEmpty) return [];
    final names = lines.first.split('\t');
    final models = <String>[];
    for (final line in lines.skip(1)) {
      final cells = line.split('\t');
      String? cell(String name) {
        final at = names.indexOf(name);
        return at < 0 || at >= cells.length ? null : cells[at];
      }

      final model = cell('model');
      final tetris = pythonFloatOf(cell('tetris')) ?? 0;
      final prompt = pythonFloatOf(cell('max_prompt')) ?? 0;
      if (model != null &&
          cell('tools') == 'yes' &&
          tetris >= _minTetris &&
          prompt >= floor &&
          (contexts[model] ?? floor) >= floor &&
          !dead.contains(providerOf(model))) {
        models.add(model);
      }
    }
    return models;
  }

  /// Whether the ranking is there and lets a model through. Needs no login.
  bool _isRanked() {
    if (!order.existsSync()) {
      log.writeln('combo kept: no ${order.path}');
      return false;
    }
    if (rankedModels().isEmpty) {
      log.writeln('combo kept: no model in ${order.path} passes the filter');
      return false;
    }
    return true;
  }

  /// The providers to leave out: those in [seen], dead now, and those seen dead
  /// before that do not answer yet.
  ///
  /// OmniRoute's own test passes a logged-out kilo-gateway every few minutes,
  /// so a sync took it back and the next free turn of the board answered 401
  /// (2026-11-29). Only a real answer of one of its models brings it back.
  Future<Set<String>> _stillDead(Set<String> seen) async {
    final dead = {
      for (final name in seen) name: isoOf(clock()),
      for (final MapEntry(:key, :value) in readState(_deadLogins).entries)
        key: pythonStrOf(value),
    };
    for (final name in _sorted(dead.keys.toSet().difference(seen))) {
      final probe = rankedModels()
          .where((model) => providerOf(model) == name)
          .firstOrNull;
      // Without a ranked model nothing of it can join the combo.
      if (probe == null) {
        dead.remove(name);
      } else if (await _answers(probe)) {
        dead.remove(name);
        log.writeln('back in: $name answered a real request');
      }
    }
    writeState(_deadLogins, dead);
    return dead.keys.toSet();
  }

  Future<bool> _answers(String model) async {
    try {
      await chat(this, model: model);
      return true;
    } on EmptyAnswer {
      return true;
    } on Exception catch (error) {
      log.writeln('still out: $model: $error');
      return false;
    }
  }

  /// The models for the combo and the providers left out; null if no model
  /// remains.
  Future<({List<String> models, List<String> dead})?> _wanted(
    Admin admin,
  ) async {
    final dead = await _stillDead(deadProviders(await admin.connections()));
    final names = _sorted(dead);
    final models = rankedModels(
      dead: dead,
      contexts: await admin.contexts(),
      floor: _minContext,
    );
    if (models.isNotEmpty) return (models: models, dead: names);
    log.writeln(
      'combo kept: no ranked model has a live login and $_minContext input '
      'tokens (dead: ${names.isEmpty ? 'none' : names.join(', ')})',
    );
    return null;
  }

  /// Builds the combo again from the ranking. False if there is nothing to
  /// build it from.
  Future<bool> refreshCombo() async {
    if (!_isRanked()) return false;
    final admin = await Admin.of(this);
    final wanted = await _wanted(admin);
    if (wanted == null) return false;
    final (:models, :dead) = wanted;
    await admin.putCombo(models);
    final out = dead.isEmpty
        ? ''
        : ' (left out, no live login: ${dead.join(', ')})';
    log.writeln('$comboName: ${models.join(' > ')}$out');
    return true;
  }

  /// Builds the combo again if a login died or came back, or if it lost its
  /// hedging. True if it changed. Does nothing while an update runs, or if the
  /// API does not answer.
  Future<bool> keepCombo() async {
    final lock = tryLock();
    if (lock == null) return false;
    final ({List<String> models, List<String> dead})? wanted;
    final bool same;
    try {
      if (!_isRanked()) return false;
      final admin = await Admin.of(this);
      wanted = await _wanted(admin);
      if (wanted == null) return false;
      final now = await admin.combo();
      same = (now?.models ?? const []).join('\n') == wanted.models.join('\n');
      if (same && hedging.entries.every((e) => now?.config[e.key] == e.value)) {
        return false;
      }
      await admin.putCombo(wanted.models);
    } on Exception catch (error) {
      log.writeln('combo sync skipped: $error');
      return false;
    } finally {
      lock.release();
    }
    if (same) {
      log.writeln('combo hedging restored: ${pythonJsonEncode(hedging)}');
      return true;
    }
    final (:models, :dead) = wanted;
    final out = dead.isEmpty
        ? ''
        : '; no live login: ${dead.join(', ')} (reconnect in the dashboard)';
    log.writeln('combo synced: ${models.join(' > ')}$out');
    await notify(
      'free-best re-synced${out.isEmpty ? ': every provider is back' : out}',
      urgency: 'low',
    );
    return true;
  }

  /// The lock of this gateway; null while an update or a check holds it.
  FileLock? tryLock() {
    final file = state('lock')..parent.createSync(recursive: true);
    return FileLock.tryOf(file.path);
  }
}

List<String> _sorted(Set<String> names) => [...names]..sort(compareByCodePoint);
