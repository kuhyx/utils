import 'dart:io';

import 'package:omniroute_offload/src/api.dart';
import 'package:omniroute_offload/src/combo.dart';
import 'package:omniroute_offload/src/docker.dart';
import 'package:omniroute_offload/src/gateway.dart';
import 'package:omniroute_offload/src/health.dart';
import 'package:omniroute_offload/src/notify.dart';
import 'package:python_compat/lock.dart';
import 'package:python_compat/python_compat.dart';

/// Moves a gateway to the newest stable image.
///
/// The new one must give a real answer; else the data and the old image come
/// back.
extension Update on Gateway {
  /// The newest stable `-web` image on the hub.
  Future<String> newestImage() async {
    final page = await call('$hub', limit: const Duration(seconds: 30));
    String? newest;
    if (page case {'results': final List<Object?> tags}) {
      for (final tag in tags.whereType<Map<String, Object?>>()) {
        final name = pythonStrOf(tag['name'] ?? '');
        if (versionOf(name) case final version?
            when newest == null || isNewer(version, versionOf(newest)!)) {
          newest = name;
        }
      }
    }
    if (newest != null) return imageOf(newest);
    throw const ApiException('no stable -web tag on Docker Hub');
  }

  Future<Verdict> _switchTo(String next) async {
    try {
      await pull(next);
      await recreate(next);
      if (await waitUp()) return await check();
      return (health: Health.down, why: '$next API never came up');
    } on Exception catch (error) {
      return (health: Health.down, why: '$error');
    }
  }

  Future<int> _upgrade(String current, File data) async {
    final newest = await newestImage();
    final have = versionOf(current);
    if (have == null || !isNewer(versionOf(newest)!, have)) {
      log.writeln('up to date: $current (newest $newest)');
      return 0;
    }
    log.writeln('updating $current -> $newest');
    final verdict = await _switchTo(newest);
    if (verdict.health == Health.ok) {
      image = newest;
      await refreshCombo();
      final text = 'updated $current -> $newest';
      return await notify(text, urgency: 'low') ? 0 : 1;
    }
    if (await status() != null) await stop();
    await restore(current, data);
    await recreate(current);
    await waitUp();
    await notify(
      'failed: $current → $newest (${verdict.why}) ↩ $current',
      urgency: 'critical',
    );
    return 1;
  }

  /// Backs up the data, then updates if there is a newer image; returns the
  /// exit code. Waits for a check that runs.
  Future<int> update() => withLock(state('lock').path, () async {
    try {
      final current = image;
      final data = await backup();
      log.writeln('backup: ${data.path}');
      return await _upgrade(current, data);
    } on Exception catch (error) {
      await notify('failed: $error', urgency: 'critical');
      return 1;
    }
  });
}
