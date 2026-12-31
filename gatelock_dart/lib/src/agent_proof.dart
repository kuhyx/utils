/// Whether an agent release really belongs to the test run of a Claude agent.
///
/// Such a release makes the lock that holds the input step back for a test.
/// It must not be a way out for the user, so it counts only while it names a
/// lock that is up, runs under a Claude Code process with every process on the
/// way younger than that lock, and is at most [kMaxRelease] old. Anything else
/// is ignored and the lock stays up.
library;

import 'dart:convert';
import 'dart:io';

import 'package:gatelock/src/claims.dart';
import 'package:gatelock/src/gate_log.dart';
import 'package:gatelock/src/posix.dart';
import 'package:python_compat/python_compat.dart';

/// The app name of a release claim.
const String kAgentApp = 'agent_release';

/// Above every locker, so the holder steps back and new ones wait.
const int kAgentRank = 9000;

/// The longest release.
const Duration kMaxRelease = Duration(minutes: 20);

const _maxDepth = 64;

/// `starttime` in `/proc/<pid>/stat`, counted after the name.
const _startField = 19;

/// One process as `/proc` shows it.
class Proc {
  /// Makes one.
  const new(this.pid, this.parent, this.start, this.exe);

  /// Its number.
  final int pid;

  /// The number of the process above it.
  final int parent;

  /// When it began, in Unix seconds.
  final double start;

  /// The path of its program, empty when unreadable.
  final String exe;
}

/// Reads processes from `/proc`, or from another tree in a test.
class ProcTable {
  /// Uses the real `/proc` unless told otherwise.
  new({this.root = '/proc', String? claudeDir, int? ticks})
    : claudeDir =
          claudeDir ??
          '${Platform.environment['HOME'] ?? ''}/.local/share/claude/versions',
      ticks = ticks ?? clockTicksPerSecond();

  /// Where the processes are.
  final String root;

  /// The folder of the Claude Code programs.
  final String claudeDir;

  /// Clock ticks in one second.
  final int ticks;

  /// When the machine started, in Unix seconds; null when unreadable.
  double? bootTime() {
    try {
      for (final line in File('$root/stat').readAsLinesSync()) {
        if (line.startsWith('btime ')) {
          return double.tryParse(line.substring(6));
        }
      }
    } on FileSystemException {
      return null;
    }
    return null;
  }

  /// The process [pid], or null when it is gone or unreadable.
  Proc? read(int pid, double boot) {
    final String stat;
    try {
      stat = utf8.decode(
        File('$root/$pid/stat').readAsBytesSync(),
        allowMalformed: true,
      );
    } on FileSystemException {
      return null;
    }
    // The name may hold any character, so the last bracket ends it.
    final end = stat.lastIndexOf(')');
    if (end < 0) return null;
    final rest = stat.substring(end + 1).trim().split(RegExp(r'\s+'));
    if (rest.length <= _startField) return null;
    final (parent, start) = (
      int.tryParse(rest[1]),
      int.tryParse(rest[_startField]),
    );
    if (parent == null || start == null) return null;
    var exe = '';
    try {
      exe = Link('$root/$pid/exe').targetSync();
    } on FileSystemException {
      // Another user's process.
    }
    return Proc(pid, parent, boot + start / ticks, exe);
  }

  /// Whether [proc] is Claude Code; an old version may be deleted already.
  bool isClaude(Proc proc) {
    final slash = proc.exe.lastIndexOf('/');
    return slash > 0 && proc.exe.substring(0, slash) == claudeDir;
  }

  /// [pid] and the processes above it, up to the nearest Claude Code.
  ///
  /// Null when there is none above, or when the way up breaks.
  List<Proc>? chainBelowClaude(int pid) {
    final boot = bootTime();
    if (boot == null) return null;
    final chain = <Proc>[];
    var at = pid;
    while (chain.length < _maxDepth && at > 1) {
      final proc = read(at, boot);
      if (proc == null) return null;
      if (isClaude(proc)) return chain;
      chain.add(proc);
      at = proc.parent;
    }
    return null;
  }
}

/// Why the process [pid] may not release [lock]; null when it may.
String? releaseRefusal(int pid, Claim lock, ProcTable procs, double now) {
  final chain = procs.chainBelowClaude(pid);
  if (chain == null || chain.isEmpty) {
    return 'pid $pid is not run by a Claude agent '
        '(no Claude Code CLI above it)';
  }
  final since = pythonInstantOf(lock.started);
  if (since == null) return "${lock.app}'s claim has no readable start";
  final early = chain.where((proc) => proc.start < secondsOf(since));
  if (early.isNotEmpty) {
    return "pid ${early.last.pid} started before ${lock.app}'s lock came up "
        '(a release is never armed ahead of a lock)';
  }
  if (now - chain.first.start > kMaxRelease.inSeconds) {
    return 'pid $pid is over ${kMaxRelease.inMinutes} min old';
  }
  return null;
}

final Set<(String, String)> _warned = {};

/// [claims] without each agent release that breaks a rule.
List<Claim> honoured(
  List<Claim> claims, {
  ProcTable? procs,
  double? now,
  GateLog warn = warnOnStderr,
}) {
  if (claims.every((claim) => claim.app != kAgentApp)) return claims;
  final table = procs ?? ProcTable();
  final at = now ?? secondsOf(DateTime.now());
  bool isReal(Claim release) {
    final lock = claims
        .where(
          (claim) =>
              claim.instanceId == release.released &&
              claim.app != kAgentApp &&
              claim.grab != 'none',
        )
        .firstOrNull;
    final why = lock == null
        ? 'it names no live lock'
        : releaseRefusal(release.pid, lock, table, at);
    if (why != null && _warned.add((release.instanceId, why))) {
      warn('agent release ${release.instanceId} ignored: $why');
    }
    return why == null;
  }

  return [
    for (final claim in claims)
      if (claim.app != kAgentApp || isReal(claim)) claim,
  ];
}
