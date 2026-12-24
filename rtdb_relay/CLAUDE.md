# rtdb_relay

`README.md` has the wire format and both APIs.

## A phone app for a server that listens only on the PC (`http_bridge`)

For a local web app whose HTTP server stays on 127.0.0.1. This worker sends
the phone's sealed requests to it and seals the answers; no port opens.

```sh
python -m rtdb_relay.http_bridge --app pacman_gui --root pacmangui/v1 \
    --base http://127.0.0.1:47433 --header-file x-pyg-phone-key:KEYFILE \
    -- pacman-yay-gui --no-window
```

- `--app`: the sign-in, in `~/.config/<app>/firebase_auth.json`. Make it once
  with crdt-sync's `python -m tool.seed_session --app <app>`. `--root`: the
  app's own place in the database.
- `--base`: `http://127.0.0.1:PORT`; any other host is refused. `--prefix`
  (default `/api/`): only paths below it. `--header`: sent with every request,
  so that the server can tell the phone apart. The phone cannot set headers.
  `--header-file NAME:PATH`: the same with the value read from a file at the
  start. Use it when the header gives rights: any local program can send a
  fixed header, and other users can read a command line.
- After `--`: starts the server when nothing listens on its port. The server
  stays a child of the bridge's systemd unit unless the command moves it out
  (`systemd-run --user`).
- Refused before the server sees it: unsealed (`unsealed`), older than 2
  minutes (`stale`), another method than GET/POST or another path
  (`forbidden`). A request that may have run is never sent twice (`broken`).
- `rtdb_relay.signin` has the sign-in parts for a worker of another kind:
  `connect(app) -> Endpoint`, `passphrase()`.

`scripts/install_http_bridge.sh UNIT DESCRIPTION BRIDGE-ARGS...` installs a bridge as a
systemd user service; each app's deploy script calls it.

The Flutter half is `relay_http_flutter/`: an `http.Client` plus the sign-in.
