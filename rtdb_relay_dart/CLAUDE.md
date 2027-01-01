# rtdb_relay (Dart, PC side)

Dart twin of the Python package `../rtdb_relay/rtdb_relay`: same nodes, same seal, same claims, same command line. The rules and their reasons stay in `../rtdb_relay`. Delete the Python part only when no app and no bridge uses it.

```dart
import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';

final endpoint = await connect('pacman_gui');            // settings and session in ~/.config
final db = endpoint.client(layout);                      // sends nothing before it can seal
db.sealer = RelaySealer((await unlockRelay(db, await readPassphrase())).cipher(), layout: layout);
await RequestServer(db, 'pc', {'echo': (body) async => {'x': body['x']}}).run();
```

- `rtdb_relay_dart.dart` is the core: REST client, stream, layout, seal. `rtdb_relay_pc.dart` adds the worker and needs `dart:io`.
- A worker that needs the id or the time of a request, or work after the answer, overrides `bodyFor`, `resultFor` or `onWritten` of `RequestServer`.
- `rtdb_relay_testing.dart` has `LiveRtdb`, a fake database on a local port.
- The core is a copy of `../rtdb_relay/dart`, which needs Flutter, so no worker could be compiled with it. A change to one goes into both. The phone package can export this core when all apps have moved to a new `crdt_sync` pin.
- `relayHttpClient` gives up on a silent server. Log an error only with `describeError`: the text of a network error has the token in it.
- The key derivation blocks the loop for about 90 ms, only at the start.
- The live bridges still run Python: `../rtdb_relay/scripts/install_http_bridge.sh`.

Differences from Python, on purpose:

- A finished result stays in memory until the database shows it. A result that could not be written is written again; Python can run the request twice.
- A failed renewal of a claim is only logged. Python throws the answer away.
- The bridge stops reading an answer at the size limit.
- The bridge waits its turn only to connect after a start, not for the whole answer.
- Query values are Dart text: `true`, not `True`. A query that is not an object is refused, also an empty text.
- The started server stays in the session of the worker.

## Commands

- test: `dart test` (`test/twin_test.dart` sends 1500 random requests through both bridges; it needs the Python of the installed bridge)
- run: `dart run rtdb_relay_dart:http_bridge --help`
