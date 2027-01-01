/// The size and speed of one real machine, from `profiles/<name>.conf`.
library;

import 'dart:io';

import 'package:vmbox/src/box.dart';
import 'package:vmbox/src/tools.dart';

/// The folder of the profiles.
String profilesDir(Settings settings) =>
    settings.get('VMBOX_PROFILES_DIR') ?? '${settings.root}/profiles';

/// Ends the program unless [profile] is the name of a profile that is there.
Future<void> checkProfile(Settings settings, String profile) async {
  if (!isPlainName(profile)) await die("invalid profile name '$profile'");
  final folder = Directory(profilesDir(settings));
  if (File('${folder.path}/$profile.conf').existsSync()) return;
  final names = [
    if (folder.existsSync())
      for (final entry in folder.listSync())
        if (entry.path.endsWith('.conf'))
          entry.path.split('/').last.replaceFirst(RegExp(r'\.conf$'), ''),
  ]..sort();
  final have = names.isEmpty ? 'none' : names.join(' ');
  await die("no such profile: '$profile' (have: $have)");
}

/// What the profile of a sandbox says.
extension BoxProfile on Box {
  /// The value of [key]; null without a profile, a line or a value.
  String? profiled(String key) {
    final profile = get('profile');
    if (profile == null || profile.isEmpty) return null;
    final value = valueIn('${profilesDir(settings)}/$profile.conf', key);
    return value == null || value.isEmpty ? null : value;
  }

  /// The options of `-drive` that slow the disk down.
  String get driveLimits {
    final bytes = profiled('disk_bps');
    final requests = profiled('disk_iops');
    return [
      if (bytes != null) ',throttling.bps-total=$bytes',
      if (requests != null) ',throttling.iops-total=$requests',
    ].join();
  }

  /// The words before qemu that give it a CPU budget; none without a quota.
  /// A scope of the user needs no root, and it becomes qemu itself.
  Future<List<String>> cpuWrap() async {
    final quota = profiled('cpu_quota');
    if (quota == null) return const [];
    if (!hasProgram('systemd-run', settings.env)) {
      await die('profile sets cpu_quota but systemd-run is missing');
    }
    final period = profiled('cpu_period');
    return [
      ...['systemd-run', '--user', '--scope', '--quiet', '--collect'],
      ...['-p', 'CPUQuota=$quota'],
      if (period != null) ...['-p', 'CPUQuotaPeriodSec=$period'],
      '--',
    ];
  }
}
