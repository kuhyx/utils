import 'dart:io';

import 'package:kuhy_credit_dart/kuhy_credit_dart.dart';
import 'package:omniroute_offload/src/combo.dart';
import 'package:omniroute_offload/src/docker.dart';
import 'package:omniroute_offload/src/gateway.dart';
import 'package:omniroute_offload/src/health.dart';
import 'package:omniroute_offload/src/update.dart';

String get _usage => '''
usage: omniroute-gateway start|health|update|backup|combo

Keeps the local OmniRoute gateway up, checked and current.

  start   (re)create the container on the pinned image and wait for its API
  health  real chat probe + fix ladder, then free-best re-synced to the live
          logins (systemd timer, every 10 min)
  update  backup + newest stable tag with rollback (systemd timer, weekly)
  backup  stop, tar the data volume, start
  combo   rebuild free-best from ~/.config/omniroute/order.tsv

Instance: OMNIROUTE_NAME / OMNIROUTE_VOLUME / OMNIROUTE_PORT (default: live).

${creditLine()}''';

/// Runs the `omniroute-gateway` command in [arguments] and returns the exit
/// code.
Future<int> runGateway(
  List<String> arguments, {
  Gateway? gateway,
  StringSink? out,
}) async {
  final target = gateway ?? Gateway();
  final say = out ?? stdout;
  try {
    switch (arguments) {
      case ['-h' || '--help']:
        say.writeln(_usage);
        return 0;
      case ['start']:
        await target.recreate(target.image);
        if (await target.waitUp()) {
          say.writeln('omniroute up: ${target.url} (${target.image})');
          return 0;
        }
        target.log.writeln(
          '${target.name} did not come up; see: docker logs ${target.name}',
        );
        return 1;
      case ['health']:
        final code = await target.checkHealth();
        // A provider whose login died leaves free-best, one that is connected
        // again comes back.
        await target.keepCombo();
        return code;
      case ['update']:
        return await target.update();
      case ['backup']:
        say.writeln((await target.backup()).path);
        return 0;
      case ['combo']:
        return await target.refreshCombo() ? 0 : 1;
      default:
        target.log.writeln(_usage);
        return 2;
    }
  } on Exception catch (error) {
    target.log.writeln('omniroute-gateway ${arguments.first}: $error');
    return 1;
  }
}
