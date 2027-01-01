/// Sign-in, then the key, then the app.
library;

import 'dart:async';

import 'package:crdt_sync_flutter/crdt_sync_flutter.dart'
    show E2ePassphraseButton;
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:relay_http_flutter/src/relay_door.dart';
import 'package:relay_http_flutter/src/relay_http_client.dart';
import 'package:rtdb_relay/rtdb_relay.dart' show SignInOutcome;

enum _Step { wait, noConfig, signIn, locked, offline, open }

/// Shows [builder] only to the owner: signed in, and with the passphrase.
class RelayGate extends StatefulWidget {
  /// Creates the gate.
  const new({required this.door, required this.builder, super.key});

  /// What to open.
  final RelayDoor door;

  /// The app behind the gate.
  final Widget Function(BuildContext context, RelayHttpClient client) builder;

  @override
  State<RelayGate> createState() => _RelayGateState();
}

class _RelayGateState extends State<RelayGate> {
  _Step _step = _Step.wait;
  String _error = '';

  @override
  void initState() {
    super.initState();
    unawaited(_check());
  }

  Future<void> _check() async {
    final step = await _next();
    if (mounted) setState(() => _step = step);
  }

  Future<_Step> _next() async {
    final RelayDoor(:isConfigured, :auth, :gate) = widget.door;
    if (!isConfigured) return _Step.noConfig;
    if (!await auth.hasSession()) return _Step.signIn;
    try {
      return await gate.unlock() ? _Step.open : _Step.locked;
    } on Exception {
      return _Step.offline;
    }
  }

  Future<void> _signIn() async {
    setState(() {
      _step = _Step.wait;
      _error = '';
    });
    try {
      final outcome = await widget.door.auth.signInWithGoogle();
      if (outcome == SignInOutcome.cancelled) _error = 'Cancelled';
    } on Object catch (error) {
      // Any failure, also a wrong account, is shown and can be tried again.
      _error = '$error';
    }
    await _check();
  }

  @override
  Widget build(BuildContext context) => switch (_step) {
    _Step.open => widget.builder(context, widget.door.client),
    _Step.wait => const _Middle([AppProgress()]),
    _Step.noConfig => _Middle([
      Icon(
        Icons.storage,
        size: _mark,
        color: Theme.of(context).colorScheme.error,
      ),
      const Text('Unconfigured'),
    ]),
    _Step.offline => _Middle([
      const Icon(Icons.cloud_off, size: _mark),
      const Text('Offline'),
      FilledButton(onPressed: _check, child: const Text('Retry')),
    ]),
    _Step.signIn => _Middle([
      const Icon(Icons.account_circle_outlined, size: _mark),
      FilledButton(onPressed: _signIn, child: const Text('Login')),
      if (_error.isNotEmpty)
        Text(
          _error,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
    ]),
    _Step.locked => _Middle([
      const Text('Passphrase'),
      E2ePassphraseButton(locked: true, onSaved: _check),
      TextButton(onPressed: _check, child: const Text('Retry')),
    ]),
  };
}

/// The size of the picture of a step.
const double _mark = 48;

class _Middle extends StatelessWidget {
  const new(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpacing.md,
            children: children,
          ),
        ),
      ),
    ),
  );
}
