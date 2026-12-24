# relay_http_flutter: how to use it in an app

A phone app for a server that listens only on the owner's PC. The app keeps
its own HTTP code and gets another `http.Client`: its requests travel sealed
through Firebase to `rtdb_relay.http_bridge` on the PC, which asks the server.
No port opens on the PC. The sign-in is that of kuhy's other PC-backed apps:
his Google account and the shared sync passphrase.

```yaml
relay_http_flutter:
  git:
    url: https://github.com/kuhyx/utils
    ref: relay_http_flutter-v0.1.0
    path: relay_http_flutter
```

```dart
import 'package:relay_http_flutter/relay_http_flutter.dart';

final door = await RelayDoor.open(firebaseConfig, base: 'pacmangui/v1');
runApp(MaterialApp(
  home: RelayGate(
    door: door,
    builder: (context, client) => MyApp(api: HttpApi(client: client)),
  ),
));
```

- `base` is the bridge's `--root`. `RelayFirebaseConfig` comes from a gitignored
  generated file; copy `app/tool/write_firebase_config.dart` from `pc-status`.
- `RelayGate` shows the sign-in, then the passphrase, then `builder`. The first
  start asks for "All files access": that is where the shared login lies, so
  that nobody has to sign in again. A no is fine.
- `RelayHttpClient` sends method, path, query and a text body. The host of the
  URL means nothing. Headers do not travel.
- An error is a `PcException`. Show its text to the user. If `mayHaveRun` is
  true, the PC may have done the work. Ask before you send it again.
- `reachable` tells if the PC gave the last answer.
- Only whole answers: no streams, no answer above 6 MB. One request costs
  about half a second, so poll once a second at most.

Android needs `android.permission.INTERNET` and, for the shared login,
`MANAGE_EXTERNAL_STORAGE`, as in `pc-status`.

Develop: `flutter analyze && flutter test`.
