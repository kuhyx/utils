# chromium (Dart)

Starts a headless Chromium of its own and talks to its pages over the DevTools protocol (CDP). For the page checks of utils: `../site_app_dart` uses it.

- `lib/src/browser.dart`: `Chromium.start`, `newPage`, `stop`. The browser picks its own port and writes it into `DevToolsActivePort` in its profile; `/usr/local/bin/chromium` is a wrapper that keeps stderr for itself. The profile is a temporary folder that goes with `stop`.
- `lib/src/session.dart`: `CdpSession` with `call`, `evaluate` and `events`. A `CdpError` with `lost` means the browser is gone.
- The browser gets no `DISPLAY` and no `WAYLAND_DISPLAY`: with one of them a Godot canvas stays black.
- Never attach to a browser that a person uses. A page of ours may only live in a browser of ours.

## Commands

- test: `dart test` (starts a real headless Chromium for some seconds)
