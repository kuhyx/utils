/// Calls the functions of a plugin, which is a bash script.
library;

import 'dart:io';

import 'package:guard_lib/src/conf.dart';
import 'package:guard_lib/src/tools.dart';

/// The code that stands for "validate said no". Any other failure is a plugin
/// that ended itself, and then guardctl ends too.
const int _no = 222;

/// A plugin sees what it saw in guardctl as a shell script: the functions of
/// common.sh and the values of the conf file. Each call is a bash of its own.
const String _call =
    '''
set -euo pipefail
guard_lib_conf="\$2" guard_lib_plugin="\$4" guard_lib_call="\$5"
source "\$1"
name="\$3" TARGET="" CANONICAL="" BIND_MOUNT="no" PLUGIN="" ALSO_WATCH=""
source "\$guard_lib_conf" >&2
[[ -n "\$CANONICAL" ]] || CANONICAL="\$GUARD_LIB_CONF_DIR/canonical/\$name"
source "\$guard_lib_plugin"
declare -f "\$guard_lib_call" >/dev/null || exit 0
if [[ "\$guard_lib_call" == validate ]]; then
    if validate "\$TARGET"; then exit 0; else exit $_no; fi
fi
"\$guard_lib_call"
''';

Future<int> _run(Guard guard, String function) async {
  final plugin = guard.plugin;
  if (plugin.isEmpty) return 0;
  if (!FileSystemEntity.isFileSync(plugin)) {
    await die('plugin script not found: $plugin');
  }
  if (!exists(commonShell)) await die('missing $commonShell');
  final code = await show('bash', [
    '-c',
    _call,
    'guardctl',
    commonShell,
    targetConf(guard.name),
    guard.name,
    plugin,
    function,
  ]);
  if (code != 0 && code != _no) throw Stop(code);
  return code;
}

/// Loads the plugin of [guard] and calls nothing, so a broken one shows early.
Future<void> checkPlugin(Guard guard) => _run(guard, '-');

/// Calls [function] of the plugin of [guard], if it has one.
Future<void> callPlugin(Guard guard, String function) async {
  final code = await _run(guard, function);
  if (code != 0) throw Stop(code);
}

/// Whether the plugin of [guard] takes the target as it is. Without a plugin
/// or its `validate`, every target is fine.
Future<bool> isValid(Guard guard) async => await _run(guard, 'validate') == 0;
