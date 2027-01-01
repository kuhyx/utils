/// A headless Chromium, and its pages over the DevTools protocol (CDP).
library;

export 'src/browser.dart' show Chromium, headlessFlags;
export 'src/session.dart' show CdpError, CdpEvent, CdpSession;
