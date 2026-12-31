import 'dart:io';

/// Takes one warning of a gate.
typedef GateLog = void Function(String message);

/// Writes `WARNING message` to stderr.
void warnOnStderr(String message) => stderr.writeln('WARNING $message');
