/// `drawSmoothly()`: an app in the browser stays smooth without WebGL.
library;

export 'smooth_web_stub.dart'
    if (dart.library.js_interop) 'smooth_web_browser.dart';
