import 'dart:async';
import 'dart:io';

import 'package:tray_icon/tray_icon.dart';

/// Says what the tray says; the second line of the menu comes with a new look.
Future<void> main() async {
  const quit = TrayItem('quit', '✕');
  const first = TrayLook(icon: 'user-away', tooltip: 'one', menu: [quit]);
  final icon = await TrayIcon.start('tray-test', first);
  icon
    ..clicks.listen((_) => stdout.writeln('click'))
    ..picks.listen((id) {
      stdout.writeln('pick $id');
      if (id == 'quit') unawaited(icon.close());
    })
    ..show(
      const TrayLook(
        icon: 'user-busy',
        tooltip: 'two',
        menu: [quit, TrayItem('second', '⟳')],
      ),
    );
  stdout.writeln('up');
  await icon.done;
  stdout.writeln('done');
}
