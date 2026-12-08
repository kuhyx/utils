# crdt_sync_flutter

The Flutter half of [`crdt_sync`](../crdt_sync_dart). Adds the OS-keystore
adapter, a persisted per-install device id, the account store and a one-call
bootstrap, so a new app reaches "syncing" without writing any of it.

## Why this exists

`crdt_sync` is pure Dart on purpose — it runs from command-line tools and from
`wake_alarm`'s headless systemd job, so it cannot depend on
`flutter_secure_storage` or the Android Google plugin. It takes closures instead.

Every Flutter app then wrote the same ~390 lines to supply those closures
(`firebase_backend.dart` + `google_sign_in_backend.dart` + `google_platform*`),
and five apps ended up carrying near-identical copies. They then **drifted**:
`todo` gained an opt-out flag and a seeded-session path that `home_inventory`
and `wake_alarm` never received, so the same bug was fixed in one copy and
left live in the others.

This package owns that glue once.

## Install

```yaml
dependencies:
  crdt_sync_flutter:
    git:
      url: https://github.com/kuhyx/utils
      ref: crdt_sync_flutter-v0.2.1
      path: crdt_sync_flutter
```

It depends on `crdt_sync` itself, so you do not need to list both unless you
use the merge primitives (`Hlc`, `Record`, `LogStore`) directly — which most
apps do.

## Adding sync to a new app

**One const and one call.**

```dart
import 'package:crdt_sync_flutter/crdt_sync_flutter.dart';

/// The shared `kuhy-syncs` project. Safe to commit: the Web API key is a
/// public identifier that already ships inside every APK, and the security
/// rules -- not its secrecy -- are what protect the data.
const kApp = SyncApp(
  project: FirebaseProject(
    apiKey: 'AIzaSyCF_sA3xCMehAYXK8eND-rAygb9NXXW_8E',
    databaseUrl:
        'https://kuhy-syncs-default-rtdb.europe-west1.firebasedatabase.app',
  ),
  expectedUid: 'OvA2REQyLIhAHOEjzwS1o877rgG3',
);

// At a sync tick:
final client = await openSync(kApp);
if (client != null) {
  // ... syncLog(client: client, deviceId: identity.deviceId, ...)
  client.close();
}
```

`openSync` returns **null when this device is not set up**, which is a normal
state and not an error — the app keeps working against its local store and
simply does not sync.

For the device id:

```dart
final identity = await loadDeviceIdentity();
// identity.deviceId -- a per-install uuid under `crdt.nodeId`
```

The key matches what the existing apps already wrote, so an app adopting this
package keeps its identity rather than appearing as a brand-new device and
re-merging its own history as a stranger's. An app migrating off a role
constant passes `legacyId: 'phone'` so skip-own-writes stays correct.

### `databaseUrl` must be the regional host

The plain `*.firebaseio.com` form answers 404 with a `correctUrl` body rather
than an obvious error, so a wrong value reads like an auth failure and wastes
a debugging session.

### `expectedUid` is load-bearing

`signInWithIdp` signs in **or signs up**. An unlinked Google account is
accepted as a new uid, authenticates fine, and is then denied every read and
write — a sync that silently never syncs. `expectedUid` catches it at
sign-in instead.

## Signing in

A first-ever install on a phone needs one Google sign-in tap and the passphrase:
these repos are public, so no login can be committed. After that the login is
kept in the OS keystore **and mirrored to `/sdcard/kuhy-sync/login.json`**, so
an uninstall and reinstall of any app comes back signed in with the passphrase
restored, nothing re-typed (see [Surviving an uninstall](#surviving-an-uninstall)).

Use [`sync_settings_ui`](../sync_settings_ui) for that screen rather than
building one; it takes the closures this package provides:

```dart
/// The project's **Web** OAuth client id, used as the audience for Android's
/// ID tokens. Public by design, exactly like the `apiKey`.
const kServerClientId = '845446124781-...apps.googleusercontent.com';

/// A **Desktop**-type OAuth client, for the loopback flow. A Web client id
/// will not work here; a Desktop client is the only type allowed to redirect
/// to loopback.
const kDesktopClientId = '845446124781-...apps.googleusercontent.com';

/// That Desktop client's secret. Google rejects the token exchange without
/// it, but treats it as non-confidential for installed apps: inject it at
/// build time (`--dart-define`), never commit it. '' sends none.
const kDesktopClientSecret = String.fromEnvironment('DESKTOP_CLIENT_SECRET');

SyncSettingsScreen(
  accountLoader: () => loadAccount(),
  accountSaver: saveAccount,
  accountClearer: clearAccount,
  sessionProbe: () => isSyncConfigured(kApp),
  firebaseFactory: () => openSync(kApp),
  googleFirebaseFactory: () => signInWithGoogle(
    kApp,
    tokenFetcher: () => googleAnyIdToken(
      serverClientId: kServerClientId,
      desktopClientId: kDesktopClientId,
      desktopClientSecret: kDesktopClientSecret,
    ),
  ),
  googleAvailable: googleAnySignInSupported(
    serverClientId: kServerClientId,
    desktopClientId: kDesktopClientId,
  ),
)
```

### One tap on every platform

[`google_account_token`](../google_account_token) wraps Android's AccountManager
(no Google client library in the APK), so a real GTK desktop build cannot use
it. This package covers both halves and picks between them:

| Platform | Flow | Entry point |
|---|---|---|
| Android | `google_account_token` plugin, OS account chooser | `googleIdToken` |
| Linux / Windows / macOS | OAuth **loopback** + PKCE, system browser | `googleDesktopIdToken` |
| Web | none (GIS renders its own button) | falls back to password |

Both return a Google ID token of the same shape, so `signInWithGoogle` cannot
tell them apart.

`googleSignInSupported(clientId)` takes the client id rather than reading a
const so its second, easily-lost conjunct — *is a client id actually compiled
in?* — cannot be dropped by a consuming app. A build that forgot the constant
would otherwise show a button that always reports "cancelled".

**`openSync` deliberately never offers Google.** It runs from background ticks
and, in some apps, before `runApp`; offering Google there would raise the OS
account picker with no user action behind it.

## Desktop provisioning

An app whose desktop build is the web build behind a local wrapper can let
that wrapper hand over a seeded session, so the account is not retyped per
machine:

```dart
const kApp = SyncApp(
  project: ...,
  expectedUid: ...,
  routes: WrapperRoutes(
    credentialsPath: '/sync-credentials',
    accountPath: '/sync-account', // optional legacy fallback
  ),
);
```

`routes` is per-app because each wrapper serves its own seeded file (the
`todo` app's is `~/.config/todo/firebase_auth.json`, written by
`seed_session.py`). Pass nothing and the whole fallback is skipped — which is
what Android does in practice, since `Uri.base` there is `file:///`.

Nothing in this package reads `~/.config/crdt-sync/` directly. That is the
desktop/Python half, reached over the wrapper's HTTP routes.

## Error and slow-wait reporting

Every error, and every wait the user sees over 1 s, goes to the PC's
`app-errors` ingest (utils `DOCS-app-errors.md`). The board turns each one into
a self-fixing ticket. Generalised from kartka.

```dart
final errors = await installAppErrors(const AppErrorsConfig(
  app: 'todo', repo: 'kuhyx/todo',
  build: int.fromEnvironment('APP_BUILD'),       // versionCode
  version: String.fromEnvironment('APP_VERSION'),
));
errors.connect(
  sink: () async => (await openFirebase())?.patchValues,   // null = signed out
  deviceId: () async => repository.nodeId,
);
// MaterialApp(navigatorObservers: [AppErrorsRouteObserver(errors)], ...)
// Wrap every loader: WaitWatch.centered('list.load')
```

`installAppErrors` chains `FlutterError.onError` and `PlatformDispatcher.onError`.
Reports are deduplicated on the device (30 s window, 20 a minute), redacted,
queued in `SharedPreferences` (so offline reports survive), and uploaded to
RTDB `/<app>/errors/<device>/<id>` with `repo`, `build` and `version`. Without
`APP_BUILD` the installed versionCode (`package_info_plus`) is the build. A spinner
inside `WaitWatch` that stays over 1 s becomes `perf.slow`. Nothing shows on
screen.

## Testing

The keystore fake ships with the package, so a consuming app does not rebuild
it:

```dart
import 'package:crdt_sync_flutter/testing/fake_secure_storage.dart';

installFakeSecureStorage(); // auto-removes on tear down
installFakeSecureStorage(throwing: true); // a host with no secret service
```

Nothing in this package's own suite reaches the network or a real keystore.

```bash
flutter test --coverage   # 35 tests, 100% line coverage
flutter analyze
```

## Not yet migrated

`todo`, `home_inventory`, `diet_guard`, `workout_app` and `wake_alarm` still
carry their own copies and stay pinned to `crdt_sync_dart-v0.10.0`. That is
deliberate — those fallbacks are load-bearing and the migration is forward-only
— but it means **a fix made here does not reach them**. Converging them is a
separate task; see the drift note above for what each copy is missing.


## Surviving an uninstall

The Keystore is wiped with the app's data on uninstall, taking the Firebase
refresh token and the E2E passphrase with it. So `login_mirror.dart` copies
three keystore entries (`firebase.account`, `firebase.credentials`,
`crdt_sync_e2e_passphrase`) into one file, `/sdcard/kuhy-sync/login.json`,
shared by every app on the phone (they use the same Firebase account and
passphrase, so a brand-new app comes back signed in too).

- **When it runs.** Every write goes through the mirror (`saveAccount`,
  `saveE2ePassphrase`, the credential store `openSync` / `signInWithGoogle`
  use). `loadAccount`, `isSyncConfigured`, `openSync` and
  `openEncryptedStoreFromKeystore` first call `syncLoginMirror()`, which
  restores whatever the keystore lacks and mirrors what the file lacks (so an
  app already signed in is mirrored on its first launch after the update). Call
  `syncLoginMirror()` yourself at startup to restore before the first screen.
- **Never overwrites.** The keystore wins while it holds a value; an empty
  value is never written to the file; only an explicit disconnect
  (`clearAccount`, `clearE2ePassphrase`) removes entries. After a disconnect an
  uninstall does not bring the account back (the opt-out flag is gone with the
  keystore, but so is the file entry).
- **Setup per app.** Declare
  `<uses-permission android:name="android.permission.MANAGE_EXTERNAL_STORAGE"/>`
  in the manifest. A fresh install is not granted it: grant it at install with
  `adb shell appops set <package> MANAGE_EXTERNAL_STORAGE allow`, or from
  Settings → All files access. Without the grant nothing is mirrored or
  restored and the calls log a warning (`syncLoginMirror()` returns
  `LoginMirrorResult.unavailable`).
- **Exposure trade-off (kuhy decides).** The refresh token and the passphrase
  sit in plain text on shared storage. Any app on the phone holding all-files
  access, and any PC the phone is plugged into, can read them: the token gives
  access to kuhy's synced data and the passphrase decrypts it. Gain: a
  reinstall is hands-free. Same trade-off workout_app accepted for its GitHub
  token. To turn it off, set `LoginMirror.directory = null` before the first
  call and delete `/sdcard/kuhy-sync`.
- Off Android the mirror is off by default (`LoginMirror.directory` is null).
