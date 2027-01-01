import 'package:omniroute_offload/src/api.dart';
import 'package:omniroute_offload/src/gateway.dart';
import 'package:omniroute_offload/src/process.dart';
import 'package:omniroute_offload/src/whole.dart';
import 'package:python_compat/python_compat.dart';

/// Tells kuhy about a gateway: a popup, and a Signal message from the account
/// of the signal bot.
extension Notify on Gateway {
  /// Sends [text] both ways and logs what fails. True if Signal took it.
  Future<bool> notify(String text, {required String urgency}) async {
    log.writeln('notify: $text');
    try {
      await _popup(text, urgency);
    } on Exception catch (error) {
      log.writeln('desktop notify failed: $error');
    }
    try {
      await _signal('OmniRoute ($name): $text');
      return true;
    } on Exception catch (error) {
      log.writeln('signal notify failed: $error');
      return false;
    }
  }

  /// Takes the place of the popup before it, so that they do not pile up.
  Future<void> _popup(String text, String urgency) async {
    final file = state('notify_id');
    final before = pythonReadText(file.path)?.trim() ?? '';
    final said = await run(
      'notify-send',
      [
        ...['--app-name=omniroute', '--print-id'],
        '--replace-id=${before.isEmpty ? '0' : before}',
        ...['--urgency=$urgency', 'OmniRoute ($name)', text],
      ],
      environment: environment,
      limit: const Duration(seconds: 10),
    );
    if (said.code != 0) throw ApiException('notify-send: ${said.err}');
    writeWhole(file, said.out);
  }

  /// Writes to the first number of the trusted inviters.
  Future<void> _signal(String text) async {
    final settings = {
      for (final line in pythonSplitLines(signalSettings.readAsStringSync()))
        if (line.indexOf('=') case final cut
            when cut >= 0 && !line.trimLeft().startsWith('#'))
          line.substring(0, cut).trim(): line.substring(cut + 1).trim(),
    };
    String setting(String name) =>
        settings[name] ??
        (throw ApiException('no $name in ${signalSettings.path}'));
    final owner = setting('TRUSTED_INVITERS').split(',').first.trim();
    await call(
      '${setting('API_BASE_URL')}/v2/send',
      body: {
        'number': setting('PHONE_NUMBER'),
        'recipients': [owner],
        'message': text,
      },
      limit: const Duration(seconds: 20),
    );
  }
}
