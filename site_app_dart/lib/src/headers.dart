/// The `Content-Security-Policy` that every app gets, in tests and live.
///
/// `connect-src 'self'` makes "no backend" a fact: the browser refuses each
/// request to another host, and the origin itself is static files. testsAndMisc
/// `linux_configuration/features/lib/static_site_caddy.sh` serves the same
/// policy, and publishing fails when the live header is not this one.
const String policy =
    "default-src 'self'; "
    "script-src 'self' 'unsafe-inline' 'unsafe-eval' 'wasm-unsafe-eval' blob:; "
    "worker-src 'self' blob:; "
    "style-src 'self' 'unsafe-inline'; "
    "img-src 'self' data: blob:; "
    "media-src 'self' data: blob:; "
    "font-src 'self' data:; "
    "connect-src 'self' data: blob:; "
    "frame-src 'self' blob:; "
    "object-src 'none'; "
    "base-uri 'self'; "
    "form-action 'self'; "
    "frame-ancestors 'self'";
