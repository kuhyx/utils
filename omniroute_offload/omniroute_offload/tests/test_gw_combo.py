from __future__ import annotations

import subprocess
import urllib.request
from typing import TYPE_CHECKING, Any

import pytest

from omniroute_offload import _gw_api as api
from omniroute_offload import _gw_combo as combo
from omniroute_offload import _gw_config as gwc
from omniroute_offload import _gw_notify as note

if TYPE_CHECKING:
    from pathlib import Path


@pytest.fixture(autouse=True)
def _isolate(monkeypatch: pytest.MonkeyPatch, tmp_path: Path) -> None:
    def blocked(*_args: Any, **_kwargs: Any) -> Any:
        msg = "real process/network access is blocked in tests"
        raise AssertionError(msg)

    monkeypatch.setenv("HOME", str(tmp_path))
    monkeypatch.setattr(subprocess, "run", blocked)
    monkeypatch.setattr(subprocess, "Popen", blocked)
    monkeypatch.setattr(urllib.request, "urlopen", blocked)
    monkeypatch.setattr(urllib.request, "build_opener", blocked)


HEADER = "model\ttools\ttetris\tmax_prompt\n"


@pytest.fixture
def cfg(tmp_path: Path) -> gwc.Config:
    made = gwc.Config.from_env({"HOME": str(tmp_path)})
    made.conf_dir.mkdir(parents=True)
    (made.conf_dir / "admin_password").write_text("pw\n")
    return made


CONNS: list[dict[str, Any]] = []
CURRENT: list[str] = []
CONTEXTS: dict[str, int] = {}
CONFIG: dict[str, Any] = {}


class FakeAdmin:
    def __init__(self, cfg: gwc.Config, password: str) -> None:
        self.pw = password
        self.upserts: list[tuple[str, list[str]]] = []

    def providers(self) -> list[dict[str, Any]]:
        return CONNS

    def combo_models(self, name: str = api.COMBO) -> list[str]:
        return CURRENT

    def contexts(self) -> dict[str, int]:
        return CONTEXTS

    def combo_config(self, name: str = api.COMBO) -> dict[str, Any]:
        return CONFIG

    def upsert_combo(self, name: str, models: list[str]) -> None:
        self.upserts.append((name, models))
        CONFIG.update(api.LATENCY)


@pytest.fixture
def admins(monkeypatch: pytest.MonkeyPatch) -> list[FakeAdmin]:
    made: list[FakeAdmin] = []
    CONNS.clear()
    CURRENT.clear()
    CONTEXTS.clear()
    CONFIG.clear()
    CONFIG.update(api.LATENCY)

    def factory(cfg: gwc.Config, password: str) -> FakeAdmin:
        made.append(FakeAdmin(cfg, password))
        return made[-1]

    monkeypatch.setattr(api, "Admin", factory)
    return made


def _write(cfg: gwc.Config, body: str) -> None:
    (cfg.conf_dir / "order.tsv").write_text(body)


def test_ranked_models_applies_every_filter_and_keeps_order(tmp_path: Path) -> None:
    order = tmp_path / "order.tsv"
    order.write_text(
        HEADER
        + "z/best\tyes\t1.0\t128000\n"
        + "a/no-tools\tno\t1.0\t128000\n"
        + "a/no-tetris\tyes\t-\t128000\n"
        + "a/low-tetris\tyes\t0.84\t128000\n"
        + "a/exact\tyes\t0.85\t16000\n"
        + "a/small-window\tyes\t0.9\t15999\n"
        + "a/no-window\tyes\t0.9\t\n"
        + "b/second\tyes\t0.9\t32000\n"
    )
    assert combo.ranked_models(order) == ["z/best", "a/exact", "b/second"]


def test_ranked_models_without_tetris_column_keeps_nothing(tmp_path: Path) -> None:
    order = tmp_path / "order.tsv"
    order.write_text("model\ttools\tmax_prompt\na/b\tyes\t99999\n")
    assert combo.ranked_models(order) == []


def test_refresh_upserts_filtered_combo(
    cfg: gwc.Config, admins: list[FakeAdmin], capsys: pytest.CaptureFixture[str]
) -> None:
    _write(cfg, HEADER + "x/one\tyes\t0.9\t128000\nx/two\tno\t0.9\t128000\n")
    assert combo.refresh(cfg) is True
    assert admins[0].pw == "pw"
    assert admins[0].upserts == [(api.COMBO, ["x/one"])]
    assert "free-best: x/one" in capsys.readouterr().err


def test_refresh_keeps_combo_when_order_missing(
    cfg: gwc.Config, admins: list[FakeAdmin], capsys: pytest.CaptureFixture[str]
) -> None:
    assert combo.refresh(cfg) is False
    assert admins == []
    assert "combo kept: no" in capsys.readouterr().err


@pytest.mark.parametrize(
    "body",
    ["", HEADER, HEADER + "x/one\tno\t0.9\t20000\n"],
    ids=["empty", "header", "none"],
)
def test_refresh_keeps_combo_when_nothing_passes(
    cfg: gwc.Config,
    admins: list[FakeAdmin],
    capsys: pytest.CaptureFixture[str],
    body: str,
) -> None:
    _write(cfg, body)
    assert combo.refresh(cfg) is False
    assert admins == []
    assert "passes the filter" in capsys.readouterr().err


def _conn(
    provider: str, status: str = "active", *, active: bool = True
) -> dict[str, Any]:
    return {"provider": provider, "testStatus": status, "isActive": active}


def test_dead_providers_are_those_with_no_usable_connection() -> None:
    conns = [
        _conn("kilo", "expired"),
        _conn("two", "expired"),
        _conn("two"),
        _conn("off", active=False),
        _conn("nope", "unauthorized"),
        _conn(
            "cool", "unavailable"
        ),  # cooling down: the ladder reactivates it, it stays
    ]
    assert combo.dead_providers(conns) == {"kilo", "off", "nope"}


def test_a_login_stays_dead_when_omniroute_resets_its_test_status() -> None:
    """Live 2026-11-29 12:37: testStatus read active, the next kilo request got 401."""
    health = {"primary": {"status": "invalid", "lastSuccess": "2026-11-29T11:01"}}
    invalid = {**_conn("kilo"), "providerSpecificData": {"apiKeyHealth": health}}
    errored = {
        **_conn("err"),
        "lastErrorType": "unauthorized",
        "lastErrorAt": "2026-11-29T11:37",
    }
    ok_key = {"primary": {"status": "active", "lastSuccess": "2026-11-29T12:00"}}
    fixed = {
        **errored,
        "provider": "fixed",
        "providerSpecificData": {"apiKeyHealth": ok_key},
    }
    limited = {**_conn("busy"), "lastErrorType": "rate_limited", "lastErrorAt": "9"}
    odd = {**_conn("odd"), "providerSpecificData": {"apiKeyHealth": "?"}}
    conns = [invalid, errored, fixed, limited, odd]
    # reconnected since its 401, or only rate limited: both stay
    assert combo.dead_providers(conns) == {"kilo", "err"}


def test_refresh_leaves_out_a_provider_whose_login_expired(
    cfg: gwc.Config, admins: list[FakeAdmin], capsys: pytest.CaptureFixture[str]
) -> None:
    _write(
        cfg,
        HEADER
        + "nv/a\tyes\t1.0\t128000\n"
        + "kilo/auto\tyes\t1.0\t128000\n"
        + "or/b\tyes\t0.9\t128000\n",
    )
    CONNS.extend([_conn("nv"), _conn("kilo", "expired"), _conn("or")])
    assert combo.refresh(cfg) is True
    assert admins[0].upserts == [(api.COMBO, ["nv/a", "or/b"])]
    assert "left out, no live login: kilo" in capsys.readouterr().err


def test_refresh_keeps_the_combo_when_every_ranked_provider_is_dead(
    cfg: gwc.Config, admins: list[FakeAdmin]
) -> None:
    _write(cfg, HEADER + "kilo/auto\tyes\t1.0\t128000\n")
    CONNS.append(_conn("kilo", "expired"))
    assert combo.refresh(cfg) is False
    assert admins[0].upserts == []


@pytest.fixture
def notices(monkeypatch: pytest.MonkeyPatch) -> list[str]:
    sent: list[str] = []
    monkeypatch.setattr(
        note, "notify", lambda _cfg, text, urgency="normal": sent.append(text) or True
    )
    return sent


def test_keep_live_puts_back_lost_hedging_quietly(
    cfg: gwc.Config, admins: list[FakeAdmin], notices: list[str]
) -> None:
    # 2026-12-07: with no hedging a hung first member held each pi call 224 s
    _write(cfg, HEADER + "nv/a\tyes\t1.0\t128000\n")
    CONNS.append(_conn("nv"))
    CURRENT.append("nv/a")
    CONFIG.clear()
    assert combo.keep_live(cfg) is True
    assert admins[-1].upserts == [(api.COMBO, ["nv/a"])]
    assert notices == []
    assert combo.keep_live(cfg) is False  # restored: nothing sent again


def test_keep_live_drops_a_dead_member_and_says_so_once(
    cfg: gwc.Config, admins: list[FakeAdmin], notices: list[str]
) -> None:
    _write(cfg, HEADER + "nv/a\tyes\t1.0\t128000\nkilo/auto\tyes\t1.0\t128000\n")
    CONNS.extend([_conn("nv"), _conn("kilo", "expired")])
    CURRENT.extend(["nv/a", "kilo/auto"])
    assert combo.keep_live(cfg) is True
    assert admins[-1].upserts == [(api.COMBO, ["nv/a"])]
    assert notices == [
        "free-best re-synced; no live login: kilo (reconnect in the dashboard)"
    ]
    CURRENT[:] = ["nv/a"]
    assert combo.keep_live(cfg) is False  # in sync: nothing sent again
    assert len(notices) == 1


def test_keep_live_brings_a_reconnected_provider_back(
    cfg: gwc.Config, admins: list[FakeAdmin], notices: list[str]
) -> None:
    _write(cfg, HEADER + "nv/a\tyes\t1.0\t128000\nkilo/auto\tyes\t1.0\t128000\n")
    CONNS.extend([_conn("nv"), _conn("kilo")])
    CURRENT.append("nv/a")
    assert combo.keep_live(cfg) is True
    assert admins[-1].upserts == [(api.COMBO, ["nv/a", "kilo/auto"])]
    assert notices == ["free-best re-synced: every provider is back"]


@pytest.fixture
def probes(cfg: gwc.Config, monkeypatch: pytest.MonkeyPatch) -> dict[str, bool]:
    """Model -> whether a real completion through it answers; records each probe."""
    (cfg.conf_dir / "api_key").write_text("k\n")
    answers: dict[str, bool] = {}

    def chat(_cfg: gwc.Config, key: str, model: str = api.COMBO, _n: int = 0) -> str:
        assert key == "k"
        answers.setdefault(f"asked:{model}", True)
        if not answers.get(model):
            msg = "HTTP Error 401: Unauthorized"
            raise api.ApiError(msg)
        return "OK"

    monkeypatch.setattr(api, "chat", chat)
    return answers


def test_keep_live_keeps_a_dead_login_out_when_omniroute_marks_it_active(
    cfg: gwc.Config,
    admins: list[FakeAdmin],
    notices: list[str],
    probes: dict[str, bool],
) -> None:
    """OmniRoute's test revived a logged-out kilo-gateway; its next request was 401."""
    _write(cfg, HEADER + "nv/a\tyes\t1.0\t128000\nkilo/auto\tyes\t1.0\t128000\n")
    CONNS.extend([_conn("nv"), _conn("kilo", "expired")])
    CURRENT.extend(["nv/a", "kilo/auto"])
    assert combo.keep_live(cfg) is True
    CURRENT[:] = ["nv/a"]
    CONNS[1] = _conn("kilo")  # OmniRoute's credential test reset it to "active"
    assert combo.keep_live(cfg) is False
    assert probes == {"asked:kilo/auto": True}
    assert admins[-1].upserts == []
    assert len(notices) == 1


def test_keep_live_takes_a_dead_login_back_once_a_real_request_answers(
    cfg: gwc.Config,
    admins: list[FakeAdmin],
    notices: list[str],
    probes: dict[str, bool],
    capsys: pytest.CaptureFixture[str],
) -> None:
    _write(cfg, HEADER + "nv/a\tyes\t1.0\t128000\nkilo/auto\tyes\t1.0\t128000\n")
    CONNS.extend([_conn("nv"), _conn("kilo", "expired")])
    CURRENT.extend(["nv/a", "kilo/auto"])
    assert combo.keep_live(cfg) is True
    CURRENT[:] = ["nv/a"]
    CONNS[1] = _conn("kilo")  # kuhy reconnected it
    probes["kilo/auto"] = True
    assert combo.keep_live(cfg) is True
    assert admins[-1].upserts == [(api.COMBO, ["nv/a", "kilo/auto"])]
    assert "back in: kilo answered a real request" in capsys.readouterr().err
    assert combo._remembered(cfg) == {}


def test_keep_live_takes_back_a_login_whose_reasoning_model_answers_no_text(
    cfg: gwc.Config,
    admins: list[FakeAdmin],
    notices: list[str],
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """kilo-auto/free spent the probe's tokens on reasoning: a 200 with no text is a working login."""
    _write(cfg, HEADER + "nv/a\tyes\t1.0\t128000\nkilo/auto\tyes\t1.0\t128000\n")
    (cfg.conf_dir / "api_key").write_text("k\n")
    CONNS.extend([_conn("nv"), _conn("kilo", "expired")])
    CURRENT.extend(["nv/a", "kilo/auto"])
    assert combo.keep_live(cfg) is True
    CURRENT[:] = ["nv/a"]
    CONNS[1] = _conn("kilo")  # kuhy signed it in from the board
    asked: list[int] = []

    def empty(_cfg: gwc.Config, _key: str, _model: str = api.COMBO, max_tokens: int = 0) -> str:
        asked.append(max_tokens)
        raise api.ApiError(api.EMPTY)

    monkeypatch.setattr(api, "chat", empty)
    assert combo.keep_live(cfg) is True
    assert admins[-1].upserts == [(api.COMBO, ["nv/a", "kilo/auto"])]
    assert combo._remembered(cfg) == {}
    assert asked == [combo.PROBE_TOKENS]
    assert combo.PROBE_TOKENS >= 200


def test_keep_live_does_nothing_while_an_update_holds_the_lock(
    cfg: gwc.Config, admins: list[FakeAdmin]
) -> None:
    _write(cfg, HEADER + "nv/a\tyes\t1.0\t128000\n")
    with gwc.locked(cfg, blocking=True):
        assert combo.keep_live(cfg) is False
    assert admins == []


def test_keep_live_survives_an_unreachable_api(
    cfg: gwc.Config, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    _write(cfg, HEADER + "nv/a\tyes\t1.0\t128000\n")

    def refused(_cfg: gwc.Config, _pw: str) -> FakeAdmin:
        msg = "refused"
        raise api.ApiError(msg)

    monkeypatch.setattr(api, "Admin", refused)
    assert combo.keep_live(cfg) is False
    assert "combo sync skipped: refused" in capsys.readouterr().err


def test_refresh_leaves_out_a_model_under_the_context_floor(
    cfg: gwc.Config, admins: list[FakeAdmin], capsys: pytest.CaptureFixture[str]
) -> None:
    """OmniRoute caps a combo at its smallest member; board turns fit 32k (T2631)."""
    _write(
        cfg,
        HEADER
        + "nv/big\tyes\t1.0\t128000\n"
        + "sea/small\tyes\t0.9\t128000\n"
        + "sea/tiny\tyes\t0.9\t128000\n"
        + "groq/measured\tyes\t0.9\t16000\n"
        + "or/unknown\tyes\t0.9\t128000\n",
    )
    CONTEXTS.update(
        {
            "nv/big": 128000,
            "sea/small": 32768,
            "sea/tiny": 16384,
            "groq/measured": 400000,
        }
    )
    assert combo.refresh(cfg) is True
    assert admins[0].upserts == [(api.COMBO, ["nv/big", "sea/small", "or/unknown"])]


def test_refresh_keeps_the_combo_when_no_model_is_big_enough(
    cfg: gwc.Config, admins: list[FakeAdmin], capsys: pytest.CaptureFixture[str]
) -> None:
    _write(cfg, HEADER + "sea/small\tyes\t0.9\t30000\n")
    assert combo.refresh(cfg) is False
    assert admins[0].upserts == []
    assert "dead: none" in capsys.readouterr().err
