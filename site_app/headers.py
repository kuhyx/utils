"""The response headers every app gets, in tests and live.

`connect-src 'self'` is what makes "no backend" a fact and not a promise: the
browser refuses any request to another host, kuhy's own services included, as
each of those lives on its own subdomain. The origin itself is static files.

testsAndMisc `linux_configuration/features/lib/static_site_caddy.sh` serves the
same policy; `publish.py` fails when the live header differs from this one.
"""

from __future__ import annotations

CSP = "; ".join(
    (
        "default-src 'self'",
        "script-src 'self' 'unsafe-inline' 'unsafe-eval' 'wasm-unsafe-eval' blob:",
        "worker-src 'self' blob:",
        "style-src 'self' 'unsafe-inline'",
        "img-src 'self' data: blob:",
        "media-src 'self' data: blob:",
        "font-src 'self' data:",
        "connect-src 'self' data: blob:",
        "frame-src 'self' blob:",
        "object-src 'none'",
        "base-uri 'self'",
        "form-action 'self'",
        "frame-ancestors 'self'",
    )
)
