"""HTTP calls to the gateway: liveness, a real chat probe, admin provider state."""

from __future__ import annotations

import http.cookiejar
import json
import urllib.error
import urllib.request
from datetime import datetime
from typing import TYPE_CHECKING, Any

if TYPE_CHECKING:
    from omniroute_offload._gw_config import Config

type Json = Any

COMBO = "free-best"
CHAT_TIMEOUT_S = 90
# Hedge a combo member that has not answered: after HEDGE_MS OmniRoute starts the next
# member too and keeps whichever answers first. Without it a member that hangs holds the
# request for its 110 s fetch timeout twice (one retry), 224 s, before the next member's
# 2 s answer: the board's pi turns sat quiet that long (todoImplementer stall-model,
# 2026-12-07). 15 s is past the first member's p95 (5.6 s; p50 1.4 s, p99 19.8 s over
# 25,744 answers), so 1 to 2 calls in 100 are hedged, and two hung members still
# answer in about 33 s.
HEDGE_MS = 15_000
LATENCY = {
    "zeroLatencyOptimizationsEnabled": True,
    "hedging": True,
    "hedgeDelayMs": HEDGE_MS,
}


class ApiError(RuntimeError):
    """The gateway answered with an error or not at all."""


def _request(
    url: str, body: object, method: str | None, headers: dict[str, str]
) -> urllib.request.Request:
    data = None if body is None else json.dumps(body).encode()
    hdrs = {"content-type": "application/json", **headers}
    return urllib.request.Request(url, data=data, method=method, headers=hdrs)


def _send(
    req: urllib.request.Request,
    timeout: float,
    opener: urllib.request.OpenerDirector | None = None,
) -> Json:
    open_ = opener.open if opener else urllib.request.urlopen
    try:
        with open_(req, timeout=timeout) as resp:
            raw = resp.read()
    except (urllib.error.URLError, TimeoutError, OSError) as err:
        msg = f"{req.full_url}: {err}"
        raise ApiError(msg) from err
    try:
        return json.loads(raw) if raw else {}
    except json.JSONDecodeError as err:
        msg = f"{req.full_url}: not JSON"
        raise ApiError(msg) from err


def call(
    url: str,
    body: dict[str, Any] | None = None,
    *,
    headers: dict[str, str] | None = None,
    timeout: float = 15,
) -> Json:
    """Send JSON (POST when body is given), return decoded JSON; ApiError on failure."""
    return _send(_request(url, body, None, headers or {}), timeout)


def alive(cfg: Config) -> bool:
    """Return True when the web server answers its auth-status endpoint."""
    try:
        call(f"{cfg.base_url}/api/auth/status", timeout=5)
    except ApiError:
        return False
    return True


EMPTY = "empty completion"  # a 200 with no text: a reasoning model out of max_tokens, or a bad answer


def chat(cfg: Config, key: str, model: str = COMBO, max_tokens: int = 300) -> str:
    """One real completion through the combo (or one model); its text, or ApiError."""
    reply = call(
        f"{cfg.base_url}/v1/chat/completions",
        {
            "model": model,
            "max_tokens": max_tokens,
            "messages": [{"role": "user", "content": "Reply with exactly: OK"}],
        },
        headers={"authorization": f"Bearer {key}"},
        timeout=CHAT_TIMEOUT_S,
    )
    try:
        text = str(reply["choices"][0]["message"]["content"] or "").strip()
    except (KeyError, IndexError, TypeError) as err:
        msg = f"unexpected reply: {str(reply)[:200]}"
        raise ApiError(msg) from err
    if not text:
        raise ApiError(EMPTY)
    return text


class Admin:
    """Cookie session on the admin API."""

    def __init__(self, cfg: Config, password: str) -> None:
        """Log in; ApiError when the password is refused."""
        self.base = cfg.base_url
        jar = http.cookiejar.CookieJar()
        self.opener = urllib.request.build_opener(
            urllib.request.HTTPCookieProcessor(jar)
        )
        self._call("/api/auth/login", {"password": password})

    def _call(self, path: str, body: object = None, method: str | None = None) -> Json:
        return _send(_request(self.base + path, body, method, {}), 15, self.opener)

    def providers(self) -> list[dict[str, Any]]:
        """Return every provider connection."""
        got = self._call("/api/providers")
        return list(got.get("connections", got) if isinstance(got, dict) else got)

    def contexts(self) -> dict[str, int]:
        """Return each model's input limit as OmniRoute's registry knows it."""
        got = self._call("/v1/models")
        rows = got.get("data", []) if isinstance(got, dict) else got
        found: dict[str, int] = {}
        for row in rows:
            limit = row.get("max_input_tokens") or row.get("context_length")
            if isinstance(limit, int) and not isinstance(limit, bool) and row.get("id"):
                found[str(row["id"])] = limit
        return found

    def combo_members(self, name: str = COMBO) -> set[str]:
        """Return provider ids the combo routes to (empty when it is missing)."""
        got = self._call("/api/combos")
        combos = got.get("combos", got) if isinstance(got, dict) else got
        return {
            str(m.get("providerId") or str(m.get("model", "")).split("/", 1)[0])
            for c in combos
            if c.get("name") == name
            for m in c.get("models", [])
            if isinstance(m, dict)
        }

    def combo_models(self, name: str = COMBO) -> list[str]:
        """Return the combo's models in priority order (empty when it is missing)."""
        got = self._call("/api/combos")
        combos = got.get("combos", got) if isinstance(got, dict) else got
        return [
            str(m.get("model", ""))
            for c in combos
            if c.get("name") == name
            for m in c.get("models", [])
            if isinstance(m, dict)
        ]

    def combo_config(self, name: str = COMBO) -> dict[str, Any]:
        """Return the combo's config (empty when it is missing or has none)."""
        got = self._call("/api/combos")
        combos = got.get("combos", got) if isinstance(got, dict) else got
        for c in combos:
            if c.get("name") == name and isinstance(c.get("config"), dict):
                return dict(c["config"])
        return {}

    def reactivate(self, conn_id: str) -> None:
        """Mark a connection active again (the PUT merges; keys are kept)."""
        self._call(f"/api/providers/{conn_id}", {"testStatus": "active"}, "PUT")

    def upsert_combo(self, name: str, models: list[str]) -> None:
        """Create or replace a priority combo that hedges a slow member (LATENCY).

        The combo's other config keys (set in the dashboard) are kept.
        """
        got = self._call("/api/combos")
        combos = got.get("combos", got) if isinstance(got, dict) else got
        found = [c for c in combos if c.get("name") == name]
        old = found[0].get("config") if found else None
        config = {**(old if isinstance(old, dict) else {}), **LATENCY}
        body = {"name": name, "models": models, "strategy": "priority", "config": config}
        ids = [c["id"] for c in found]
        if ids:
            self._call(f"/api/combos/{ids[0]}", body, "PUT")
        else:
            self._call("/api/combos", body)


def cooldown_until(conn: dict[str, Any]) -> datetime | None:
    """Return the latest cooldown end of a connection (top level or per key)."""
    stamps = [conn.get("rateLimitedUntil")]
    health = (conn.get("providerSpecificData") or {}).get("apiKeyHealth") or {}
    stamps += [k.get("cooldownUntil") for k in health.values() if isinstance(k, dict)]
    parsed = [_parse(s) for s in stamps if isinstance(s, str)]
    valid = [p for p in parsed if p is not None]
    return max(valid) if valid else None


def _parse(stamp: str) -> datetime | None:
    try:
        return datetime.fromisoformat(stamp)
    except ValueError:
        return None
