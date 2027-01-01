import 'package:omniroute_offload/src/api.dart';
import 'package:omniroute_offload/src/combo.dart';
import 'package:omniroute_offload/src/docker.dart';
import 'package:omniroute_offload/src/gateway.dart';
import 'package:omniroute_offload/src/notify.dart';
import 'package:python_compat/python_compat.dart';

const Duration _restartGap = Duration(minutes: 30);
const String _alert = 'alert.json';

/// How a gateway is.
enum Health {
  /// It answers.
  ok,

  /// Every provider cools down: nothing here can mend that.
  degraded,

  /// It does not answer.
  down,
}

/// The health of a gateway and the reason.
typedef Verdict = ({Health health, String why});

/// Checks a gateway by a real answer of the combo, and mends it.
///
/// What it tries: start the container again if it or its API is dead, at most
/// once in half an hour; then mark the providers active again whose cooldown is
/// over. It tells kuhy once per outage, and once a day that all cool down.
extension Check on Gateway {
  /// Waits until the API answers; false if it does not in time.
  Future<bool> waitUp() async {
    final waited = Stopwatch()..start();
    while (waited.elapsed < patience) {
      if (await isAlive(this)) return true;
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    return await isAlive(this);
  }

  /// The connections that the combo uses.
  Future<List<Map<String, Object?>>> _members(Admin admin) async {
    final connections = await admin.connections();
    final providers = (await admin.combo())?.providers ?? const {};
    return [
      for (final connection in connections)
        if (providers.contains(connection['provider']) &&
            pythonTruthOf(connection['isActive']))
          connection,
    ];
  }

  bool _isCooling(Map<String, Object?> connection) =>
      cooldownOf(connection)?.isAfter(clock()) ?? false;

  /// How it is, by one real question.
  Future<Verdict> check() async {
    if (!await isAlive(this)) {
      return (health: Health.down, why: 'API not answering');
    }
    final String why;
    try {
      await chat(this);
      return (health: Health.ok, why: 'chat answered');
    } on Exception catch (error) {
      why = 'chat failed: $error';
    }
    try {
      final members = await _members(await Admin.of(this));
      if (members.isEmpty || !members.every(_isCooling)) {
        return (health: Health.down, why: why);
      }
      return (
        health: Health.degraded,
        why: 'all ${members.length} combo providers cooling down',
      );
    } on Exception catch (error) {
      return (health: Health.down, why: '$why; admin API: $error');
    }
  }

  Future<void> _startAgain(Map<String, Object?> state) async {
    final last = state['last_restart'];
    final at = pythonInstantOf(last);
    if (at != null && clock().difference(at) < _restartGap) {
      log.writeln('restart skipped: last one at $last');
      return;
    }
    state['last_restart'] = isoOf(clock());
    if (await status() == null) {
      log.writeln('container missing: recreating');
      await recreate(image);
    } else {
      log.writeln('restarting container');
      await restart();
    }
    await waitUp();
  }

  /// Marks the stuck providers active; true if there was one.
  Future<bool> _reactivate() async {
    final admin = await Admin.of(this);
    final stuck = [
      for (final member in await _members(admin))
        if (member['testStatus'] != 'active' && !_isCooling(member)) member,
    ];
    for (final member in stuck) {
      log.writeln('reactivating ${pythonStrOf(member['provider'])}');
      await admin.reactivate(pythonStrOf(member['id']));
    }
    return stuck.isNotEmpty;
  }

  Future<Verdict> _heal(Map<String, Object?> state) async {
    Future<Verdict> look(String when) async {
      final verdict = await check();
      log.writeln('$when: ${verdict.health.name}: ${verdict.why}');
      return verdict;
    }

    var verdict = await look('check');
    if (verdict.health == Health.down &&
        (await status() != 'running' || !await isAlive(this))) {
      await _startAgain(state);
      verdict = await look('after restart');
    }
    if (verdict.health == Health.down &&
        await isAlive(this) &&
        await _reactivate()) {
      verdict = await look('after reactivate');
    }
    return verdict;
  }

  Future<int> _report(Map<String, Object?> state, Verdict verdict) async {
    switch (verdict.health) {
      case Health.ok:
        if (!pythonTruthOf(state.remove('down_since'))) return 0;
        return await notify('free-best ✓', urgency: 'low') ? 0 : 1;
      case Health.degraded:
        final today = isoOf(clock()).substring(0, 10);
        if (state['degraded_day'] == today) return 0;
        state['degraded_day'] = today;
        final text = 'degraded: ${verdict.why}';
        return await notify(text, urgency: 'low') ? 0 : 1;
      case Health.down:
        if (!pythonTruthOf(state['down_since'])) {
          state['down_since'] = isoOf(clock());
          await notify('DOWN: ${verdict.why}', urgency: 'critical');
        }
        return 1;
    }
  }

  /// Checks and mends once; returns the exit code, 1 if it stays down. Does
  /// nothing while an update runs.
  Future<int> checkHealth() async {
    final lock = tryLock();
    if (lock == null) {
      log.writeln('update in progress: health skipped');
      return 0;
    }
    try {
      final state = readState(_alert);
      Verdict verdict;
      try {
        verdict = await _heal(state);
      } on Exception catch (error) {
        verdict = (health: Health.down, why: 'fix ladder failed: $error');
      }
      final code = await _report(state, verdict);
      writeState(_alert, state);
      log.writeln('result: ${verdict.health.name}');
      return code;
    } finally {
      lock.release();
    }
  }
}
