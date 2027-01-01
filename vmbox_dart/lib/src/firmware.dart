/// Optional UEFI firmware (OVMF) for a sandbox; the default is SeaBIOS.
library;

import 'dart:convert';
import 'dart:io';

import 'package:vmbox/src/box.dart';
import 'package:vmbox/src/tools.dart';

/// The readable OVMF file [kind]: `executable` or `nvram-template`.
///
/// `VMBOX_OVMF_CODE` and `VMBOX_OVMF_VARS` win; else the descriptor of the
/// package edk2-ovmf says where the files are.
Future<String> firmwareFile(Settings settings, String kind) async {
  final path =
      settings.get(
        kind == 'executable' ? 'VMBOX_OVMF_CODE' : 'VMBOX_OVMF_VARS',
      ) ??
      await _fromDescriptor(settings, kind);
  if (!_isReadable(path)) await die('OVMF $kind not readable: $path');
  return path;
}

Future<String> _fromDescriptor(Settings settings, String kind) async {
  final descriptor =
      settings.get('VMBOX_OVMF_DESCRIPTOR') ??
      '/usr/share/qemu/firmware/60-edk2-ovmf-x86_64-4m.json';
  if (!_isReadable(descriptor)) {
    await die(
      'no OVMF descriptor at $descriptor '
      '-- install edk2-ovmf (${settings.root}/install.sh)',
    );
  }
  try {
    if (jsonDecode(File(descriptor).readAsStringSync()) case {
      'mapping': final Map<String, Object?> mapping,
    }) {
      if (mapping[kind] case {'filename': final String path}) return path;
    }
  } on FormatException {
    // Said below.
  }
  return await die('OVMF descriptor $descriptor has no mapping.$kind.filename');
}

bool _isReadable(String path) {
  try {
    File(path).openSync().closeSync();
    return true;
  } on FileSystemException {
    return false;
  }
}

/// The firmware of a sandbox.
extension BoxFirmware on Box {
  /// `bios` or `uefi` for the next start: `VMBOX_FIRMWARE`, then the notes.
  Future<String> firmware() async {
    final noted = get('firmware') ?? '';
    final chosen =
        settings.get('VMBOX_FIRMWARE') ?? (noted.isEmpty ? 'bios' : noted);
    if (chosen != 'bios' && chosen != 'uefi') {
      await die("unknown firmware '$chosen' (expected bios or uefi)");
    }
    return chosen;
  }

  /// Gives the sandbox an unused UEFI memory.
  Future<void> newEfiVars() async {
    final template = await firmwareFile(settings, 'nvram-template');
    if (await show('install', ['-m', '644', template, efiVars]) != 0) {
      await die('could not create $efiVars');
    }
  }

  /// What qemu gets for the firmware; nothing for bios.
  Future<List<String>> firmwareWords() async {
    if (await firmware() != 'uefi') return const [];
    final code = await firmwareFile(settings, 'executable');
    if (!File(efiVars).existsSync()) await newEfiVars();
    return [
      // The code is a file of the system, so read-only.
      ...['-drive', 'if=pflash,format=raw,unit=0,readonly=on,file=$code'],
      ...['-drive', 'if=pflash,format=raw,unit=1,file=$efiVars'],
    ];
  }
}
