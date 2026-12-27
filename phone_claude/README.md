# `phone_claude` asks Claude on the phone

My apps use this when they cannot reach my PC.
It asks `Claude Code` on the phone, with my own plan.
It can also ask the small model on the phone.
The `claude-phone` app does all that work.
You can use it on `Android` only.
On a PC, you get `PhoneClaudeException(not_installed)`.

```yaml
  phone_claude:
    git:
      url: https://github.com/kuhyx/utils
      ref: phone_claude-v0.1.1
      path: phone_claude
```

## Your app asks the PC first

With `relay_http_flutter`, you write this:

```dart
final answered = await askInOrder<Summary>(
  desktop: () => relay.summarize(text),
  phone: PhoneAsk(prompt: prompt),
  read: (answer) => Summary.parse(answer.text),
  unreachable: (e) => e is PcException && !e.mayHaveRun,
);
```

You set `unreachable` to true only when the PC did not run it.
If you do not, you can get the work twice.

## An app with a queue gives two more things

You give `patience`: how long to wait for the PC.
You give `withdraw`: it takes the request back.
You see `true` if the PC never ran it.
If the phone then fails, you queue the request again.

## You take a request back

You can close your app.
The phone still runs your request.
You can still call `cancel(id)`.
It gives `true`: the phone stops your request.
It gives `false`: do not send it to the PC.

## You get error codes

You get most codes from `claude-phone`.
The package adds `disconnected` when `claude-phone` stops.

## You let `backend()` use plain `HTTP`

You get an `HTTP` link to `127.0.0.1`.
You must let your app send plain `HTTP` there.
You set this in `network_security_config.xml`.

## You test your app with a fake

Your tests use `FakePhoneClaude` from `package:phone_claude/testing.dart`.
You test this package with `flutter test`.
You test its `Android` code with `scripts/test_android.sh`.
