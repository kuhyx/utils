import 'dart:convert';

import 'package:test/test.dart';
import 'package:tray_icon/tray_icon.dart';

void main() {
  test('a look comes back from the thread of GTK as it went', () {
    const look = TrayLook(
      icon: 'user-busy',
      tooltip: 'żółw\n"2"',
      menu: [TrayItem('again', '⟳'), TrayItem('quit', '✕')],
    );
    final json = jsonEncode(look);
    final back = TrayLook.fromJson(jsonDecode(json) as Map<String, Object?>);
    expect(jsonEncode(back), json);
    expect(back.menu.last.label, '✕');
  });
}
