# flutter_web_drive (Dart)

Dart twin of `../flutter_web_drive`: same verbs, same words, same exit codes, same commands to the browser, same state file, same MCP tools. What it does and why stays in `../flutter_web_drive/README.md`.

One program: `flutter_web_drive [--app APP] VERB ...`, and `flutter_web_drive mcp` serves the tools over stdio. From Dart: `Driver`. The DevTools connection is `package:chromium`; the verbs are in `actions.dart`, the JavaScript for the page in `page_js.dart` (a copy of `semantics.py`; the twin test fails when they differ).

A test never reaches the real systemd: put a `systemctl` and a `systemd-run` of its own first on `PATH`, and set `FWD_ARTEFACTS`. Never try it on port 9222, that is Steam.

Differences from Python, on purpose:

- A connection that ends, a broken state file, a picture or text file that cannot be used: one line and an exit code, not a traceback.
- `-h` prints one page for all verbs.
- `nan` and `inf` are bad arguments.
- MCP tools run one after the other, in the order of the calls. Python runs them side by side, so a tap and the text after it could change places.
- A wrong argument of an MCP tool is named without the type code and the link of pydantic.

A new rule goes into both twins in one commit; the twin tests fail if they differ.

## Commands

- test: `dart test` (`test/twin_*_test.dart` share the cases of `twin.dart`, which gives random pages and verbs to both twins, `SEED` and `ROUNDS` change them; `test/mcp_test.dart` compares the MCP servers; `test/browser_test.dart` starts a real Chromium). The Python twin needs `/usr/bin/python3` with `mcp` and `websocket-client`.
- run: `dart run flutter_web_drive --app x tree`
